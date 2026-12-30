import Foundation
import Observation

/// Makes new outfits for a dancer: OpenAI redraws them in other clothes, and the result joins their wardrobe.
@MainActor @Observable
final class Tailor {
    struct Idea: Identifiable, Sendable {
        var name: String, icon: String, wish: String
        var id: String { name }
    }

    static let ideas = [
        Idea(name: "Disco Night", icon: "sparkles", wish: "A seventies disco look: a gold sequined shirt with a wide collar, flared white trousers and platform shoes"),
        Idea(name: "Black Tie", icon: "wineglass", wish: "An elegant tailored midnight blue velvet tuxedo with satin lapels, a white shirt, a bow tie and polished black shoes"),
        Idea(name: "Streetwear", icon: "headphones", wish: "An oversized graphic hoodie in washed black, cargo trousers, chunky white sneakers and a beanie"),
        Idea(name: "Pop Star", icon: "music.mic", wish: "A K-pop stage outfit: a cropped jacket in pearl white with silver chains over a black top, fitted trousers with straps, and boots"),
        Idea(name: "Rock Legend", icon: "guitars", wish: "A worn black leather biker jacket over a band T-shirt with an abstract print, slim ripped jeans, a studded belt and boots"),
        Idea(name: "Neon Cyberpunk", icon: "bolt.fill", wish: "A futuristic techwear jacket in matte black with glowing cyan and magenta piping, matching trousers and armoured boots"),
        Idea(name: "Astronaut", icon: "moon.stars", wish: "A slim modern astronaut suit in white with orange accents and mission patches, with boots and no helmet"),
        Idea(name: "Superhero", icon: "bolt.shield", wish: "An original superhero suit in deep red and gold with sculpted armour panels, boots and a belt, without a cape or mask"),
        Idea(name: "Eighties Workout", icon: "figure.dance", wish: "An eighties aerobics look: a colour-block windbreaker in turquoise, pink and yellow, matching track trousers, a sweatband and high-top sneakers"),
        Idea(name: "Winter Cosy", icon: "snowflake", wish: "A chunky Nordic knitted sweater in red and cream, corduroy trousers, a woollen scarf and fur-lined boots"),
    ]

    let sketcher = Sketcher()
    /// Who the wish is for, and what they have on.
    private(set) var client: (id: String, wearing: String?)?
    var wish = "" { didSet { if wish != oldValue { sketcher.forget() } } }
    var quality = OpenAIImages.Quality.best { didSet { if quality != oldValue { sketcher.forget() } } }

    var isWorking: Bool { sketcher.step != nil }
    var canStart: Bool { client != nil && !isWorking && !tidyWish.isEmpty }
    private var tidyWish: String { wish.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The next outfit starts from what this dancer has on. Drawings of anybody or anything else are of no use then.
    func measure(_ model: ImportedModel) {
        guard !isWorking, client?.id != model.id || client?.wearing != model.wearing else { return }
        if client?.id != model.id { wish = ""; sketcher.problem = nil }
        sketcher.forget()
        client = (model.id, model.wearing)
    }

    /// Named after the idea it came from, or else the first few words of the wish.
    var outfitName: String {
        if let idea = Self.ideas.first(where: { $0.wish == tidyWish }) { return idea.name }
        var words = tidyWish.split { !$0.isLetter && !$0.isNumber && $0 != "’" && $0 != "'" && $0 != "-" }.map(String.init)
        while let first = words.first, words.count > 1, ["a", "an", "the", "wearing", "in", "make", "with", "some"].contains(first.lowercased()) { words.removeFirst() }
        return ModelLibrary.displayName(words.prefix(3).joined(separator: " "))
    }

    /// `look` gives the pictures of the dancer as they are now.
    func start(with painter: OpenAIImages, look: @escaping () async throws -> [DancerPrompt.View: Data], deliver: @escaping (_ file: URL, _ drawings: [DancerPrompt.View: Data], _ name: String) async throws -> Void) {
        guard canStart else { return }
        let wish = tidyWish, name = outfitName
        var now: [DancerPrompt.View: Data]?
        sketcher.start(with: painter, quality: quality) { view in
            if now == nil { now = try await look() }
            guard let picture = now?[view] else { throw ModelLibrary.Failure.unreadable }
            return Sketcher.Request(prompt: DancerPrompt.outfit(view, wish: wish), pictures: [picture])
        } deliver: { [self] file in
            do { try await deliver(file, sketcher.references, name) } catch let failure as KeptHead.Failure {
                // The same drawings would only fail again.
                sketcher.forget()
                throw failure
            }
            self.wish = ""
        }
    }
}
