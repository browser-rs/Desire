import Foundation

// E2E fixture: build a one-slide PPTX with a tiny PNG.
// Copied next to PresentationWriter.swift as main.swift and compiled by pptx-image-e2e.py.
let args = CommandLine.arguments
guard args.count >= 2 else { exit(2) }
let png = Data(base64Encoded:
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMB/axKm4sAAAAASUVORK5CYII=")!
let slide = PresentationDeck.Slide(
    title: "Picture", bullets: [], notes: [],
    imageData: png, imageExtension: "png",
    imageWidth: 1, imageHeight: 1)
let deck = PresentationDeck(title: "Image Deck", slides: [slide])
guard PresentationWriter.write(deck, to: URL(fileURLWithPath: args[1])) else { exit(1) }
