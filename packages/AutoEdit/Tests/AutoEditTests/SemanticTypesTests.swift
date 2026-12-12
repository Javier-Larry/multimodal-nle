import Foundation
import Testing
@testable import AutoEdit

@Suite("Semantic DTOs")
struct SemanticTypesTests {
    @Test("decodes the sidecar analyze response")
    func decodesAnalysis() throws {
        let json = """
        {
          "asset_id": "abc",
          "path": "/tmp/talk.mov",
          "duration": 19.3,
          "transcript": [
            {
              "start": 0.0,
              "end": 19.1,
              "text": "大家好，今天聊聊颜色。",
              "words": [
                { "start": 0.0, "end": 0.5, "text": "大家好" },
                { "start": 0.5, "end": 1.5, "text": "今天聊聊颜色。" }
              ]
            }
          ],
          "scenes": [
            { "index": 0, "start": 0.0, "end": 4.0 }
          ],
          "embedded_scenes": 1,
          "whisper_model": "small",
          "embed_model": "OFA-Sys/chinese-clip-vit-base-patch16"
        }
        """
        let analysis = try JSONDecoder().decode(
            SemanticAnalysis.self,
            from: Data(json.utf8)
        )
        #expect(analysis.assetID == "abc")
        #expect(analysis.transcript.count == 1)
        #expect(analysis.transcript[0].words.count == 2)
        #expect(analysis.scenes[0].index == 0)
        #expect(analysis.embeddedScenes == 1)
        #expect(analysis.embedModel?.contains("chinese-clip") == true)
    }

    @Test("decodes search matches and status")
    func decodesSearchAndStatus() throws {
        let matchJSON = """
        {
          "query": "蓝色",
          "matches": [
            {
              "asset_id": "abc",
              "scene_index": 2,
              "start": 4.0,
              "end": 8.0,
              "score": 0.41
            }
          ]
        }
        """
        struct Payload: Decodable {
            let matches: [SemanticMatch]
        }
        let payload = try JSONDecoder().decode(
            Payload.self,
            from: Data(matchJSON.utf8)
        )
        #expect(payload.matches.count == 1)
        #expect(payload.matches[0].sceneIndex == 2)
        #expect(abs(payload.matches[0].score - 0.41) < 1e-9)

        let statusJSON = """
        { "version": "0.2.0", "indexed_assets": 2, "indexed_scenes": 9 }
        """
        let status = try JSONDecoder().decode(
            SemanticStatus.self,
            from: Data(statusJSON.utf8)
        )
        #expect(status.indexedAssets == 2)
        #expect(status.indexedScenes == 9)
    }
}
