import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

extension SortingModel {
    /// The model of Apple Intelligence, which runs on the Mac itself: nothing it is asked leaves the Mac.
    /// There is one from macOS 26 on, where Apple Intelligence is turned on.
    public static let apple = SortingModel(
        availability: {
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) {
                switch SystemLanguageModel.default.availability {
                case .available: return .ready
                case .unavailable(.deviceNotEligible): return .never
                case .unavailable: return .notNow
                }
            }
            #endif
            return .never
        },
        answer: { question, asking in
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) { return try await AppleModel.answer(to: question, asking: asking) }
            #endif
            throw CocoaError(.featureUnsupported)
        }
    )
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
private enum AppleModel {
    /// One app at a time, each asked anew. Asked about all of them at once, the model put every browser of a real
    /// Dock in one wrong category, and asked at the same time it took twice as long.
    static func answer(to question: SortingQuestion, asking: SortingModel.Asking) async throws -> SortingModel.Answer {
        let schema = try GenerationSchema(
            root: DynamicGenerationSchema(name: "Category", anyOf: question.answers), dependencies: []
        )
        var places: [String: String] = [:]
        var failure: Error?
        var unanswered = 0
        for item in question.items {
            try Task.checkCancellation()
            await asking(item)
            do {
                let session = LanguageModelSession(instructions: SortingQuestion.instructions)
                // The same answer every time.
                let reply = try await session.respond(
                    to: question.prompt(for: item), schema: schema, options: GenerationOptions(samplingMode: .greedy)
                )
                places[item.id] = question.categoryID(for: try reply.content.value(String.self))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A name the model will not answer about, for one. The app stays where it is.
                failure = error
                unanswered += 1
            }
        }
        try Task.checkCancellation()
        if unanswered == question.items.count, let failure { throw failure }
        return SortingModel.Answer(places: places, unanswered: unanswered)
    }
}
#endif
