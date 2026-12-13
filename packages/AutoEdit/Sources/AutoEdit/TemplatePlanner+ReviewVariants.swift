import EditTools
import Foundation
import TimelineCore

extension TemplatePlanner {
    func variantTexts(
        request: TemplateRequest,
        body: ReviewBody
    ) -> [TemplateTextClip] {
        switch request.template {
        case .tutorial:
            return body.speech.enumerated().compactMap { index, clip in
                guard index % 3 == 0,
                      let range = range(
                          start: EditTime.seconds(clip.destRange.start) + 0.1,
                          duration: 1.3
                      ) else {
                    return nil
                }
                return TemplateTextClip(
                    content: "第 \(index / 3 + 1) 步",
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
