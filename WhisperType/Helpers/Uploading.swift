import Foundation

/*
 * Sends one audio block to the transcription backend the user picked (see TranscriptionBackend.swift).
 * Groq gets the m4a block as a multipart upload. OpenRouter (Cohere) gets JSON with base64 audio.
 * The local backend skips the network and runs Cohere on this Mac (LocalCohere.swift).
 * Cloud uploads retry once on failure.
 */

struct TranscriptionResult {
    let segmentTranscript: String
}

enum TranscriptionError: LocalizedError {
    case error(String)

    var errorDescription: String? {
        switch self {
        case .error(let message):
            return message
        }
    }
}

struct UploadOptions {
    let audioURL: URL
    let audioData: NSData
    let language: String
    let prompt: String?
}

private let groqTranscriptionsURL = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!
private let groqModel = "whisper-large-v3"
private let openRouterTranscriptionsURL = URL(string: "https://openrouter.ai/api/v1/audio/transcriptions")!
private let openRouterCohereModel = "cohere/transcribe-2-nano"

private func makeUploadSession(timeout: TimeInterval) -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = timeout
    configuration.timeoutIntervalForResource = timeout
    configuration.waitsForConnectivity = false
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false

    return URLSession(configuration: configuration)
}

func uploadRecording(options: UploadOptions) async throws -> TranscriptionResult {
    let backend = TranscriptionBackend.selected
    if backend == .localCohere {
        let text = try await LocalCohere.shared.transcribe(audioURL: options.audioURL, language: options.language)
        return TranscriptionResult(segmentTranscript: text)
    }

    guard let apiKey = backend.apiKey else {
        throw TranscriptionError.error("Add your \(backend.providerName) API key in Settings → API Key")
    }

    let maxAttempts = 2
    var lastError: Error?

    for attempt in 1...maxAttempts {
        do {
            let request = try makeRequest(backend: backend, options: options, apiKey: apiKey)
            return try await performUpload(request: request, providerName: backend.providerName)
        } catch {
            lastError = error

            if attempt < maxAttempts {
                continue
            }
        }
    }

    throw lastError ?? TranscriptionError.error("Maximum retry attempts exceeded")
}

private func makeRequest(backend: TranscriptionBackend, options: UploadOptions, apiKey: String) throws -> URLRequest {
    switch backend {
    case .groqWhisper:
        return makeGroqRequest(options: options, apiKey: apiKey)
    case .openRouterCohere:
        return try makeOpenRouterRequest(options: options, apiKey: apiKey)
    case .localCohere:
        preconditionFailure("The local backend doesn't make network requests")
    }
}

private func makeBaseRequest(url: URL, apiKey: String, timeout: TimeInterval) -> URLRequest {
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    request.timeoutInterval = timeout
    request.cachePolicy = .reloadIgnoringLocalCacheData
    request.assumesHTTP3Capable = false
    return request
}

private func makeGroqRequest(options: UploadOptions, apiKey: String) -> URLRequest {
    let boundary = UUID().uuidString
    var request = makeBaseRequest(url: groqTranscriptionsURL, apiKey: apiKey, timeout: 5)
    request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

    var fields = ["model": groqModel]
    if options.language != "auto" {
        fields["language"] = options.language
    }
    if let prompt = options.prompt {
        fields["prompt"] = prompt
    }

    request.httpBody = makeMultipartBody(
        boundary: boundary, fields: fields, audioData: options.audioData as Data)
    return request
}

// Cohere ignores the prompt, so custom spellings don't apply here.
// OpenRouter rejects "m4a" for Cohere, but the same m4a bytes labeled "mp3" transcribe fine.
private func makeOpenRouterRequest(options: UploadOptions, apiKey: String) throws -> URLRequest {
    var request = makeBaseRequest(url: openRouterTranscriptionsURL, apiKey: apiKey, timeout: 15)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")

    var body: [String: Any] = [
        "model": openRouterCohereModel,
        "input_audio": ["data": (options.audioData as Data).base64EncodedString(), "format": "mp3"],
    ]
    if options.language != "auto" {
        body["language"] = options.language
    }

    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return request
}

private func performUpload(request: URLRequest, providerName: String) async throws -> TranscriptionResult {
    let timeout = request.timeoutInterval
    let session = makeUploadSession(timeout: timeout)
    defer {
        session.finishTasksAndInvalidate()
    }

    let data: Data
    let response: URLResponse
    do {
        (data, response) = try await session.data(for: request)
    } catch let error as NSError {
        if error.code == NSURLErrorTimedOut {
            throw TranscriptionError.error("Request timed out after \(Int(timeout)) seconds")
        } else {
            throw TranscriptionError.error("Network error: \(error.localizedDescription)")
        }
    }

    guard let httpResponse = response as? HTTPURLResponse else {
        throw TranscriptionError.error("Invalid response from \(providerName)")
    }

    let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]

    if httpResponse.statusCode != 200 {
        let error = json?["error"] as? [String: Any]
        let errorMessage = error?["message"] as? String ?? "HTTP \(httpResponse.statusCode)"
        throw TranscriptionError.error("\(providerName) error: \(errorMessage)")
    }

    guard let text = json?["text"] as? String else {
        throw TranscriptionError.error("\(providerName) response missing transcript")
    }

    return TranscriptionResult(segmentTranscript: text.trimmingCharacters(in: .whitespacesAndNewlines))
}

private func makeMultipartBody(boundary: String, fields: [String: String], audioData: Data) -> Data {
    var body = Data()

    for (name, value) in fields {
        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        body.append("\(value)\r\n")
    }

    body.append("--\(boundary)\r\n")
    body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\n")
    body.append("Content-Type: audio/m4a\r\n\r\n")
    body.append(audioData)
    body.append("\r\n--\(boundary)--\r\n")

    return body
}

private extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}
