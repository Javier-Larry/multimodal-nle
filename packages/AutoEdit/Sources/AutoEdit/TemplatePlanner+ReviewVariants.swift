import EditTools
import Foundation
import TimelineCore

extension TemplatePlanner {
    func variantTexts(
        request: TemplateRequest,
        body: ReviewBody,
        cuts: [SpeechSegment]
    ) -> [TemplateTextClip] {
        switch request.template {
        case .tutorial:
            let stepIndices = TutorialStepDetector.indices(
                texts: cuts.map(\.text)
            )
            return stepIndices.enumerated().compactMap { order, index in
                guard body.speech.indices.contains(index),
                      let range = range(
                          start: EditTime.seconds(
                              body.speech[index].destRange.start
                          ) + 0.1,
                          duration: 1.3
                      ) else {
                    return nil
                }
                return TemplateTextClip(
                    content: "第 \(order + 1) 步",
                    destRange: range,
                    role: .chapter,
                    positionY: 0.28,
                    entrance: .slideLeft
                )
            }
        case .interview:
            let host = request.hostName.trimmingCharacters(in: .whitespaces)
            guard !host.isEmpty,
                  let first = body.speech.first,
                  let last = body.speech.last,
                  let range = range(
                      start: EditTime.seconds(first.destRange.start),
                      duration: EditTime.seconds(last.destRange.end)
                          - EditTime.seconds(first.destRange.start)
                  ) else {
                return []
            }
            return [
                TemplateTextClip(
                    content: host,
                    destRange: range,
                    role: .nameCard,
                    positionY: 0.28,
                    entrance: .none
                )
            ]
        case .review, .vlog, .promo:
            return []
        }
    }
}
