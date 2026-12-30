import simd

struct Finish: Sendable, Equatable {
    var rgb: V3
    var roughness: Float = 0.75
    var metalness: Float = 0
    var glow: Float = 0

    init(_ hex: UInt32, roughness: Float = 0.75, metalness: Float = 0, glow: Float = 0) {
        rgb = V3(Float((hex >> 16) & 255), Float((hex >> 8) & 255), Float(hex & 255)) / 255
        self.roughness = roughness
        self.metalness = metalness
        self.glow = glow
    }
}

enum HairStyle: Sendable { case short, spiky, bob, long, ponytail, spaceBuns, bun, afro, mohawk, sidePart }
enum Extra: Sendable { case glasses, shades, headphones, cap, beanie, mustache, medallion, belt, zip, stripes, hood, scarf }

struct HumanLook: Sendable {
    var skin: Finish
    var hair: HairStyle
    var hairColor: Finish
    var top: Finish
    /// 0 = shoulder, 1 = elbow, 2 = wrist.
    var sleeve: Float = 0.6
    var bottom: Finish
    /// 0 = hip, 1 = knee, 2 = ankle.
    var trouser: Float = 1.92
    var looseness: Float = 1
    var accent: Finish
    var shoes: Finish
    var extras: Set<Extra> = []
}

enum CritterKind: Sendable { case panda, bear, bunny, cat, frog }

struct CritterLook: Sendable {
    var kind: CritterKind
    var fur: Finish
    var belly: Finish
    var limbs: Finish
    var accent: Finish
}

enum Look: Sendable {
    case human(HumanLook)
    case critter(CritterLook)
    case robot(shell: Finish, joints: Finish, glow: Finish)
    case alien(skin: Finish, suit: Finish, glow: Finish)
    case astronaut(suit: Finish, accent: Finish, visor: Finish)
    /// Loaded from a file rather than sculpted.
    case model(ImportedModel)
}

struct CharacterSpec: Identifiable, Sendable {
    let id: String
    let name: String
    let tagline: String
    var proportions = Proportions()
    let look: Look
    let signature: Move
}

extension CharacterSpec {
    /// Realistic people. Their portraits for the gallery are in Cast; the 3D files are downloaded from GitHub when somebody asks for them.
    static let realistic: [CharacterSpec] = [
        CharacterSpec(
            id: "cast-officer", name: "Officer Vance", tagline: "Arresting moves",
            look: .model(ImportedModel(id: "cast-officer", name: "Officer Vance", file: "cast-officer.glb")), signature: .disco),
        CharacterSpec(
            id: "cast-bride", name: "Bride", tagline: "First dance, every dance",
            look: .model(ImportedModel(id: "cast-bride", name: "Bride", file: "cast-bride.glb")), signature: .salsa),
        CharacterSpec(
            id: "cast-rani", name: "Rani", tagline: "Coins that keep the beat",
            look: .model(ImportedModel(id: "cast-rani", name: "Rani", file: "cast-rani.glb")), signature: .hipCircles),
    ]

    /// Only in the gallery for those who know the secret word.
    static let hidden: [CharacterSpec] = [
        CharacterSpec(
            id: "cast-anime", name: "Anime", tagline: "Now you see her",
            look: .model(ImportedModel(id: "cast-anime", name: "Anime", file: "cast-anime.glb")), signature: .groove),
        CharacterSpec(
            id: "cast-vera", name: "Vera", tagline: "You found her",
            look: .model(ImportedModel(id: "cast-vera", name: "Vera", file: "cast-vera.glb")), signature: .bodyWave),
    ]

    /// Sculpted in code.
    static let roster: [CharacterSpec] = [
        CharacterSpec(
            id: "nova", name: "Nova", tagline: "Neon space buns",
            proportions: Proportions(leg: 0.98, shoulder: 0.150, hip: 0.088, head: 1.05, limb: 0.92, belly: 0.94),
            look: .human(HumanLook(
                skin: Finish(0xC68642), hair: .spaceBuns, hairColor: Finish(0x2E1A47),
                top: Finish(0x7C4DFF), sleeve: 1.85, bottom: Finish(0x23233A), looseness: 1.15,
                accent: Finish(0x3DFFD2, glow: 0.35), shoes: Finish(0xF4F4F8),
                extras: [.zip, .stripes])),
            signature: .handsUp),
        CharacterSpec(
            id: "leo", name: "Leo", tagline: "Disco never died",
            proportions: Proportions(leg: 1.06, shoulder: 0.170, head: 0.98, limb: 1),
            look: .human(HumanLook(
                skin: Finish(0x8D5524), hair: .afro, hairColor: Finish(0x1C120C, roughness: 1),
                top: Finish(0xFFB300), sleeve: 1.9, bottom: Finish(0xF7F1E3), looseness: 1.1,
                accent: Finish(0xFFD54F, roughness: 0.25, metalness: 0.9), shoes: Finish(0x7B2D26, roughness: 0.3),
                extras: [.medallion, .belt, .shades])),
            signature: .disco),
        CharacterSpec(
            id: "mika", name: "Mika", tagline: "Bubblegum hoodie",
            proportions: Proportions(leg: 0.90, torso: 0.96, shoulder: 0.150, head: 1.14, limb: 0.98),
            look: .human(HumanLook(
                skin: Finish(0xFFDBC0), hair: .bob, hairColor: Finish(0xFF6FA5),
                top: Finish(0xFFF1F6), sleeve: 1.92, bottom: Finish(0x5C6BC0), trouser: 1.9, looseness: 1.3,
                accent: Finish(0xFF6FA5), shoes: Finish(0xFF6FA5),
                extras: [.hood])),
            signature: .floss),
        CharacterSpec(
            id: "dash", name: "Dash", tagline: "Street style",
            proportions: Proportions(leg: 1.0, shoulder: 0.172, head: 1.0, limb: 1.06),
            look: .human(HumanLook(
                skin: Finish(0xE0AC69), hair: .short, hairColor: Finish(0x2B1B12),
                top: Finish(0xE53935), sleeve: 0.85, bottom: Finish(0x37474F), looseness: 1.35,
                accent: Finish(0xFFFFFF), shoes: Finish(0xFAFAFA),
                extras: [.cap])),
            signature: .runningMan),
        CharacterSpec(
            id: "ruby", name: "Ruby", tagline: "Tracksuit champion",
            proportions: Proportions(leg: 1.05, shoulder: 0.155, hip: 0.088, head: 1.0, limb: 0.94, belly: 0.95),
            look: .human(HumanLook(
                skin: Finish(0xF1C27D), hair: .ponytail, hairColor: Finish(0xB23A1E),
                top: Finish(0x00897B), sleeve: 1.92, bottom: Finish(0x00897B), looseness: 1.1,
                accent: Finish(0xFFFFFF), shoes: Finish(0xFF7043),
                extras: [.zip, .stripes])),
            signature: .charleston),
        CharacterSpec(
            id: "otis", name: "Otis", tagline: "Still got it at 74",
            proportions: Proportions(leg: 0.88, torso: 1.0, shoulder: 0.160, head: 1.06, limb: 1.04, belly: 1.28),
            look: .human(HumanLook(
                skin: Finish(0xF3CFB3), hair: .sidePart, hairColor: Finish(0xECEFF1),
                top: Finish(0x6D8B74), sleeve: 1.88, bottom: Finish(0x8D6E63), looseness: 1.15,
                accent: Finish(0xD9B08C), shoes: Finish(0x4E342E, roughness: 0.4),
                extras: [.glasses, .mustache, .belt])),
            signature: .twist),
        CharacterSpec(
            id: "zara", name: "Zara", tagline: "Lost in the headphones",
            proportions: Proportions(leg: 1.02, shoulder: 0.152, hip: 0.088, head: 1.04, limb: 0.93, belly: 0.96),
            look: .human(HumanLook(
                skin: Finish(0x6F4427), hair: .long, hairColor: Finish(0x17131F),
                top: Finish(0xFFD54F), sleeve: 0.7, bottom: Finish(0x1E88E5), looseness: 1.2,
                accent: Finish(0xFF5252), shoes: Finish(0xFFFFFF),
                extras: [.headphones])),
            signature: .groove),
        CharacterSpec(
            id: "kai", name: "Kai", tagline: "Loud and louder",
            proportions: Proportions(leg: 1.04, shoulder: 0.165, head: 1.0, limb: 0.95),
            look: .human(HumanLook(
                skin: Finish(0xFFE0BD), hair: .mohawk, hairColor: Finish(0x39FF88),
                top: Finish(0x1B1B1F, roughness: 0.35), sleeve: 1.9, bottom: Finish(0x3A3A44), looseness: 0.95,
                accent: Finish(0xD7DCE0, roughness: 0.25, metalness: 0.9), shoes: Finish(0x111114, roughness: 0.35),
                extras: [.zip, .belt])),
            signature: .airGuitar),
        CharacterSpec(
            id: "juno", name: "Juno", tagline: "Cosy and on beat",
            proportions: Proportions(leg: 0.94, shoulder: 0.150, head: 1.10, limb: 1.0, belly: 1.05),
            look: .human(HumanLook(
                skin: Finish(0xA9714B), hair: .bob, hairColor: Finish(0x4A2C1A),
                top: Finish(0xD84315), sleeve: 1.92, bottom: Finish(0x3E4A61), looseness: 1.2,
                accent: Finish(0xFFE0B2), shoes: Finish(0x795548),
                extras: [.beanie, .scarf])),
            signature: .stepClap),
        CharacterSpec(
            id: "bamboo", name: "Bamboo", tagline: "Panda with rhythm",
            proportions: Proportions(leg: 0.72, torso: 1.05, arm: 0.92, shoulder: 0.165, hip: 0.10, head: 1.28, limb: 1.4, belly: 1.5),
            look: .critter(CritterLook(
                kind: .panda, fur: Finish(0xF8F8F4, roughness: 0.95), belly: Finish(0xFFFFFF, roughness: 0.95),
                limbs: Finish(0x26262B, roughness: 0.95), accent: Finish(0x43A047))),
            signature: .raiseRoof),
        CharacterSpec(
            id: "biscuit", name: "Biscuit", tagline: "Big bear energy",
            proportions: Proportions(leg: 0.76, torso: 1.1, arm: 0.95, shoulder: 0.175, hip: 0.10, head: 1.25, limb: 1.45, belly: 1.55),
            look: .critter(CritterLook(
                kind: .bear, fur: Finish(0xA9673A, roughness: 0.95), belly: Finish(0xE8C39E, roughness: 0.95),
                limbs: Finish(0xA9673A, roughness: 0.95), accent: Finish(0xE53935))),
            signature: .bodyWave),
        CharacterSpec(
            id: "clover", name: "Clover", tagline: "All bounce",
            proportions: Proportions(leg: 0.80, arm: 0.9, shoulder: 0.145, hip: 0.09, head: 1.22, limb: 1.15, belly: 1.2),
            look: .critter(CritterLook(
                kind: .bunny, fur: Finish(0xF3E5F5, roughness: 0.95), belly: Finish(0xFFFFFF, roughness: 0.95),
                limbs: Finish(0xF3E5F5, roughness: 0.95), accent: Finish(0xF48FB1))),
            signature: .pogo),
        CharacterSpec(
            id: "miso", name: "Miso", tagline: "Nine lives, one groove",
            proportions: Proportions(leg: 0.86, arm: 0.95, shoulder: 0.140, hip: 0.085, head: 1.2, limb: 1.02, belly: 1.08),
            look: .critter(CritterLook(
                kind: .cat, fur: Finish(0xF59E42, roughness: 0.95), belly: Finish(0xFFF3E0, roughness: 0.95),
                limbs: Finish(0xF59E42, roughness: 0.95), accent: Finish(0x26C6DA))),
            signature: .spin),
        CharacterSpec(
            id: "ribbit", name: "Ribbit", tagline: "Hops on the one",
            proportions: Proportions(leg: 0.84, arm: 1.0, shoulder: 0.150, hip: 0.10, head: 1.2, limb: 1.0, belly: 1.4),
            look: .critter(CritterLook(
                kind: .frog, fur: Finish(0x66BB6A, roughness: 0.5), belly: Finish(0xDCEDC8, roughness: 0.5),
                limbs: Finish(0x66BB6A, roughness: 0.5), accent: Finish(0xFFCA28))),
            signature: .pogo),
        CharacterSpec(
            id: "bolt", name: "Bolt", tagline: "Does the robot. Is the robot.",
            proportions: Proportions(leg: 0.92, shoulder: 0.185, hip: 0.09, head: 1.15, limb: 1.1),
            look: .robot(
                shell: Finish(0xDDE3EA, roughness: 0.3, metalness: 0.35),
                joints: Finish(0x37474F, roughness: 0.4, metalness: 0.6),
                glow: Finish(0x29E7FF, glow: 1)),
            signature: .robot),
        CharacterSpec(
            id: "zorp", name: "Zorp", tagline: "Came for the bass",
            proportions: Proportions(leg: 1.04, arm: 1.08, shoulder: 0.130, hip: 0.075, head: 1.3, limb: 0.78, belly: 0.85),
            look: .alien(
                skin: Finish(0x8BE36B, roughness: 0.45),
                suit: Finish(0x4527A0, roughness: 0.35, metalness: 0.2),
                glow: Finish(0xFF4FD8, glow: 0.8)),
            signature: .bodyWave),
        CharacterSpec(
            id: "comet", name: "Comet", tagline: "One small step-touch",
            proportions: Proportions(leg: 0.92, shoulder: 0.175, hip: 0.095, head: 1.2, limb: 1.35, belly: 1.25),
            look: .astronaut(
                suit: Finish(0xF5F6F8, roughness: 0.7),
                accent: Finish(0xFF6D00),
                visor: Finish(0xE8A33D, roughness: 0.08, metalness: 1)),
            signature: .disco),
    ]
}
