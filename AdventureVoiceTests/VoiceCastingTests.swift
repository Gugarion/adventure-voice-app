import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A new character gets a voice of their own gender, whatever the story left out. Names are made up.
final class VoiceCastingTests: XCTestCase {
    private func sex(_ voice: String, _ look: String = "") -> AdultLooks.Sex? { VoiceCasting.sex(voice: voice, look: look) }

    private let voices = [
        VoiceCasting.Option(id: "f1", label: "One", female: true, british: false),
        VoiceCasting.Option(id: "f2", label: "Two", female: true, british: true),
        VoiceCasting.Option(id: "m1", label: "Three", female: false, british: false),
        VoiceCasting.Option(id: "u1", label: "Unsaid", female: nil, british: false),
    ]

    func testTheVoiceLineSaysIt() {
        XCTAssertEqual(sex("female, 40s, gravelly"), .female)
        XCTAssertEqual(sex("Male, hoarse"), .male)
        XCTAssertEqual(sex("an old woman, dry and slow"), .female)
        XCTAssertEqual(sex("a fisherman, blunt"), .male)
        XCTAssertEqual(sex("a fisherwoman, blunt"), .female)
        XCTAssertEqual(sex("male, light and feminine"), .male)
        XCTAssertEqual(sex("male, warm", "A woman's cloak over grey mail."), .male)
    }

    func testTheLookSaysItWhenTheVoiceLineDoesNot() {
        XCTAssertEqual(sex("low and gravelly", "A woman of forty, broad build."), .female)
        XCTAssertEqual(sex("low and gravelly", "Forty. Broad build. A scar over his left eye."), .male)
        XCTAssertEqual(sex("", "Nineteen. Red hair down to her waist."), .female)
        XCTAssertEqual(sex("", "A grey-haired queen in blue."), .female)
        XCTAssertEqual(sex("", "The mountain of a man in a green coat."), .male)
    }

    func testSheOrHeGoesBeforeATitle() {
        XCTAssertEqual(sex("", "A wizard in grey robes, she carries a staff."), .female)
        XCTAssertEqual(sex("", "A witch hunter in black. He limps."), .male)
        XCTAssertEqual(sex("", "Sworn under the old king, she wears his badge."), .female)
        XCTAssertEqual(sex("", "A wizard with a white beard."), .male)
        XCTAssertEqual(sex("", "A woman of forty; he taught her."), .female)
    }

    func testOtherPeopleDoNotCount() {
        XCTAssertEqual(sex("male, speaks softly to her"), .male)
        XCTAssertNil(sex("speaks softly to her"))
        XCTAssertNil(sex("gentle with the girl"))
        XCTAssertNil(sex("sounds like a tired old man", "Tall, grey coat."))
        XCTAssertEqual(sex("", "Twenty. Wears her father's coat."), .female)
        XCTAssertEqual(sex("", "Thirty. His mother's ring on a cord."), .male)
        XCTAssertEqual(sex("", "Lean, black hair, his sister's old scarf."), .male)
        XCTAssertEqual(sex("", "A man carrying a small girl."), .male)
        XCTAssertEqual(sex("", "Carries a small boy on her back."), .female)
    }

    func testNothingSaysIt() {
        XCTAssertNil(sex(""))
        XCTAssertNil(sex("calm, human, German accent", "A talisman on a cord. Brown cloak."))
        XCTAssertNil(sex("a man-made hum", "A brass machine."))
    }

    func testOnlyVoicesKnownToFit() {
        for key in ["odile", "marl", "pip", "corin", "sable", "tov"] {
            XCTAssertEqual(VoiceCasting.pick(key: key, voice: "", look: "A woman of thirty.", from: voices, avoid: [])?.female, true)
            XCTAssertEqual(VoiceCasting.pick(key: key, voice: "male", look: "", from: voices, avoid: [])?.id, "m1")
        }
    }

    func testAUsedVoiceOfTheRightGenderBeforeAWrongOne() {
        XCTAssertEqual(VoiceCasting.pick(key: "marl", voice: "male", look: "", from: voices, avoid: ["m1"])?.id, "m1")
        XCTAssertEqual(VoiceCasting.pick(key: "odile", voice: "female", look: "", from: voices, avoid: ["f1"])?.id, "f2")
    }

    func testNoVoiceBeforeAWrongOne() {
        let women = voices.filter { $0.female == true }, unsaid = voices.filter { $0.female == nil }
        XCTAssertNil(VoiceCasting.pick(key: "marl", voice: "male", look: "", from: women, avoid: []))
        XCTAssertNil(VoiceCasting.pick(key: "marl", voice: "male", look: "", from: unsaid, avoid: []))
        XCTAssertNil(VoiceCasting.pick(key: "marl", voice: "", look: "", from: [], avoid: []))
        XCTAssertNotNil(VoiceCasting.pick(key: "marl", voice: "calm", look: "", from: unsaid, avoid: []), "unknown gender: any voice")
    }

    func testAnAccentOnlyChoosesAmongTheFitting() {
        XCTAssertEqual(VoiceCasting.pick(key: "odile", voice: "female, Scottish", look: "", from: voices, avoid: [])?.id, "f2")
        XCTAssertEqual(VoiceCasting.pick(key: "marl", voice: "male, Scottish", look: "", from: voices, avoid: [])?.id, "m1")
    }

    func testTheSameCharacterGetsTheSameVoice() {
        let first = VoiceCasting.pick(key: "odile", voice: "female", look: "", from: voices, avoid: [])
        XCTAssertEqual(first, VoiceCasting.pick(key: "odile", voice: "female", look: "", from: voices, avoid: []))
    }

    func testPitch() {
        XCTAssertEqual(VoiceCasting.pitch(voice: "female, cold and clipped", look: "A woman of thirty."), 1)
        XCTAssertEqual(VoiceCasting.pitch(voice: "male, 19 years old, told to hurry", look: ""), 1)
        XCTAssertEqual(VoiceCasting.pitch(voice: "female, aged 30", look: ""), 1)
        XCTAssertEqual(VoiceCasting.pitch(voice: "female, soft", look: "A young woman of nineteen."), 1, "a young adult is no child")
        XCTAssertEqual(VoiceCasting.pitch(voice: "an old man, dry", look: ""), 0.92)
        XCTAssertEqual(VoiceCasting.pitch(voice: "male, 70s", look: ""), 0.92)
        XCTAssertEqual(VoiceCasting.pitch(voice: "male, dry", look: "A man of sixty-five."), 0.92)
        XCTAssertEqual(VoiceCasting.pitch(voice: "", look: "A boy of nine."), 1.08)
    }
}
