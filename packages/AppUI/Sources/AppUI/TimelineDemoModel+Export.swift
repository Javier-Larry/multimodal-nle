import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Exports the current sequence through the same composition path as the
    /// preview. The UI stays responsive because progress is reported on the
    /// main actor by the exporter.
    public func exportMovie(
        to url: URL,
        preset: ExportPreset = .youtube
    ) async {
        guard !isExporting else { return }
        guard let sequence = currentSequence else {
            fail("没有可导出的序列。")
            return
        }
        guard !assetURLs.isEmpty else {
            fail("先导入真实视频，再导出成片。")
            return
        }

        let job = RenderJob(name: url.lastPathComponent, url: url)
        renderJobs.insert(job, at: 0)
        renderJobs = Array(renderJobs.prefix(10))
        currentRenderJobID = job.id
        isExporting = true
        exportProgress = 0
        let exporter = SequenceExporter()
        self.exporter = exporter
        defer {
            isExporting = false
            currentRenderJobID = nil
            self.exporter = nil
        }

        await runExport(
            job: job,
            sequence: sequence,
            url: url,
            preset: preset,
            exporter: exporter
        )
    }

    private func runExport(
        job: RenderJob,
        sequence: Sequence,
        url: URL,
        preset: ExportPreset,
        exporter: SequenceExporter
    ) async {
        do {
            let plan = try CompositionPlan.make(sequence: sequence, in: project)
            let settings = try preset.settings(
                outputURL: url,
                frameRate: project.frameRate
            )
            _ = try await exporter.export(
                plan: plan,
                assets: assetURLs,
                settings: settings,
                progress: { [weak self] value in
                    guard let self else { return }
                    self.exportProgress = value
                    self.updateJob(job.id) { current in
                        current.progress = value
                    }
                }
            )
            updateJob(job.id) { current in
                current.status = .done
                current.progress = 1
            }
            succeed("已导出 \(url.lastPathComponent)。")
        } catch {
            updateJob(job.id) { current in
                current.status = .failed
                current.message = error.localizedDescription
            }
            fail("导出失败：\(error.localizedDescription)")
        }
    }

    public func cancelExport() {
        exporter?.cancel()
    }

    private func updateJob(
        _ id: UUID,
        _ mutate: (inout RenderJob) -> Void
    ) {
        guard let index = renderJobs.firstIndex(where: { $0.id == id }) else {
            return
        }
        mutate(&renderJobs[index])
    }
}
