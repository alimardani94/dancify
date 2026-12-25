/// What OpenAI is asked to draw. It can't make 3D files, so it draws the person from three sides
/// in a pose Dancify can measure, and `PhotoBody` makes the 3D figure from those.
enum DancerPrompt {
    enum View: String, CaseIterable, Sendable { case front, back, side }

    static func text(_ view: View, photos: Int, notes: String) -> String {
        let notes = String(notes.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
        let wish = notes.isEmpty ? "" : """


            CHANGES THE USER ASKED FOR
            \(notes)
            Follow these for clothing, hair, accessories and body, but keep the framing, pose and background rules below.
            """
        return """
            You are a professional 3D character artist preparing orthographic modelling reference of a real person for a realistic digital human.

            \(source(view, photos: photos))

            IDENTITY
            Preserve the person exactly as they are: facial identity and proportions, apparent age, skin tone and complexion, face shape, eyes, eyebrows, nose, lips, jawline, hairstyle, hair colour and density, facial hair, build, clothing, footwear, glasses and other worn accessories. Keep natural asymmetry. Do not beautify, slim, age or restyle them.
            Where the photograph doesn't show part of the body, complete it with anatomically plausible proportions, and with everyday clothes and shoes that match what is visible. The person is always fully dressed.
            Leave out phones, bags, mirrors, furniture, other people and anything held in the hands.

            REALISM
            Photorealistic, with human proportions exactly as in the photograph, natural skin with pores, real fabric with seams and folds. Not anime, cartoon, doll, mannequin or plastic. No oversized head or eyes.\(wish)

            POSE
            Strict T-pose, standing upright and symmetrical. Both arms straight out sideways, exactly horizontal at shoulder height, elbows straight. Palms face forward, thumbs up, fingers straight and together. Legs straight and slightly apart with a clear gap between them, feet flat and parallel, toes forward. Head level, neutral relaxed face, mouth closed, eyes open. Hair falls behind the shoulders and doesn't touch the arms.

            VIEW
            \(direction(view))
            Orthographic, telephoto look without perspective, camera level at chest height.

            FRAMING
            One single figure, centred, entirely inside the picture with a small margin on every side. The top of the hair, both hands and the soles of both shoes are fully visible. Nothing is cropped.

            LIGHT
            Even, soft, shadowless light from all sides, as for a texture scan: no highlights, no cast shadows, no rim light.

            BACKGROUND
            Fully transparent. No floor, no shadow under the feet, no text, no labels, no grid, no border, no extra views.
            """
    }

    private static func source(_ view: View, photos: Int) -> String {
        let many = photos > 1
        switch view {
        case .front:
            return many
                ? "The \(photos) attached photographs show the same person. Combine them to redraw that person."
                : "The attached photograph shows one person. If there are several people in it, use the most prominent one. Redraw that person."
        case .back, .side:
            return "The first attached picture is the finished front view of the character. The other \(many ? "pictures are photographs" : "picture is a photograph") of the same person. Draw the very same character again from another side, at exactly the same size and height, with identical clothes, colours, hair and body."
        }
    }

    private static func direction(_ view: View) -> String {
        switch view {
        case .front: "Exactly from the front. The person faces the camera."
        case .back: "Exactly from behind, turned 180 degrees. Only the back of the head, back and heels are visible, no face."
        case .side: "Exact side profile, turned 90 degrees. The nose and toes point to the right edge of the picture. The arms are still stretched out sideways, so one points straight at the camera and hides the other. They are seen end-on and cover only the shoulder, not the chest, back or face. The legs line up behind each other."
        }
    }
}
