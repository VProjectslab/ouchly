import Foundation

/// A named set of sounds covering the app events.
/// Files live in Resources/Sounds/<id>/ inside the app bundle;
/// user recordings live in Application Support and override pack sounds.
struct SoundPack: Identifiable, Codable, Equatable, Hashable {
    enum Tier: String, Codable {
        case free
        case pro
    }

    let id: String
    let name: String
    let blurb: String
    let sfSymbol: String
    let tier: Tier

    /// Built-in packs. Sound files arrive at stage 8; selection works already.
    static let builtin: [SoundPack] = [
        SoundPack(id: "meme",  name: "Meme",        blurb: "Airhorns, boings and sad trombones",          sfSymbol: "face.smiling",      tier: .free),
        SoundPack(id: "spicy", name: "Spicy",       blurb: "Moans. You asked for it",      sfSymbol: "flame",             tier: .free),
        SoundPack(id: "cat",   name: "Cat",         blurb: "Meow, purr, hiss",             sfSymbol: "cat",               tier: .free),
        SoundPack(id: "door",  name: "Creaky Door", blurb: "Old wooden door hinge",        sfSymbol: "door.left.hand.open", tier: .free),
    ]

    static func byID(_ id: String) -> SoundPack? {
        builtin.first { $0.id == id }
    }
}

/// Monetization stub. Always true for now; the single point where
/// a real license check would plug in later.
enum Licensing {
    static func isPro() -> Bool { true }
}
