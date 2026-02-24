//
//  ContentView.swift
//  NoteApp
//
//  Created by Ahmet Buğra Özcan on 24.02.2026.
//

import SwiftUI

struct ContentView: CanvasScreen {
    var body: some View {
#if os(iOS)
        MetalCanvasScreen()
#else
        Text("Metal render iskeleti bu sürümde iOS hedefi için yapılandırıldı.")
            .padding()
#endif
    }
}

#if os(iOS)
private struct MetalCanvasScreen: View {
    var body: some View {
        MetalCanvasRepresentable()
            .ignoresSafeArea()
    }
}
#endif

#Preview {
    ContentView()
}
