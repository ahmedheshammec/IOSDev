
//
//  AVPlayerLayerView.swift
//  VaultTok
//
//  UIViewRepresentable that hosts an AVPlayerLayer — gives us a
//  full-screen, no-controls video surface (TikTok-style).
//

import SwiftUI
import AVFoundation

struct AVPlayerLayerView: UIViewRepresentable {

    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.player = player
    }
}

// MARK: - PlayerUIView

final class PlayerUIView: UIView {

    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    var player: AVPlayer? {
        get { playerLayer.player }
        set {
            playerLayer.player = newValue
            playerLayer.videoGravity = .resizeAspect
        }
    }
}
