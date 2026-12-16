//
//  RecordingView.swift
//  WhisperType
//
//  Created by Vojtech Rinik on 20/12/2024.
//

import SwiftUI

struct RecordingView: View {
    @EnvironmentObject var recordingManager: RecordingManager
    @State private var state: RecordingState = .idle
    @State private var showFlash = false

    var body: some View {
        ZStack {
            Group {
                if state == .recording {
                    if let warning = recordingManager.warning {
                        Text(warning).foregroundStyle(.white)
                    } else {
                        soundwave
                            .padding(.vertical, 6)
                            .mask(
                                LinearGradient(
                                    gradient: Gradient(stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .white, location: 0.1),
                                        .init(color: .white, location: 0.9),
                                        .init(color: .clear, location: 1)
                                    ]),
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    }
                } else if state == .transcribing {
                    IndicatorView()
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 25)
                        .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 5)
            
            if showFlash {
                Color.white
                    .opacity(showFlash ? 0.8 : 0)
            }
        }
        .onChange(of: recordingManager.state, initial: true) { _, newState in
            // We don't wanna show idle state in UI
            if newState != .idle {
                state = newState
            }
        }
        .onChange(of: recordingManager.isStartingParagraph) { _, pressed in
            if pressed {
                withAnimation(.easeOut(duration: 0.03)) {
                    showFlash = true
                }
                // Start a timer to hide the flash and reset hasPressedReturn
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        showFlash = false
                    }
                    recordingManager.isStartingParagraph = false
                }
            }
        }
    }
    
    @ViewBuilder
    private var soundwave: some View {
        switch SoundwaveStyle.current {
        case .waves:
            SoundwaveView(soundwaveData: recordingManager.soundwaveData)
        case .bars:
            SpectrumBarsView(spectrumData: recordingManager.spectrumData)
        }
    }
}
