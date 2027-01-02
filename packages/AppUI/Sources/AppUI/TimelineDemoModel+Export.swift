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
        guard currentSequence != nil else {
            fail("没有可导出的序列。")
            return
        }
        guard !assetURLs.isEmpty else {
            fail("先导入真实视频，再导出成片。")
            return
        }
        let job = RenderJob(name: url.lastPathComponent, url: url, preset: preset)
        insertJob(job)
        await runJob(job.id)
    }

    /// Adds an export to the persisted queue without starting it. The user can
    /// keep editing or quit; queued jobs reload on the next launch.
    public func enqueueExport(
        to url: URL,
        preset: ExportPreset = .youtube
    ) {
        guard currentSequence != nil, !assetURLs.isEmpty else {
            fail("先打开有素材的工程，再加入导出队列。")
            return
        }
        let job = RenderJob(
            name: url.lastPathComponent,
            url: url,
            preset: preset,
            status: .queued
        )
        insertJob(job)
        succeed("已加入导出队列：\(job.name)。")
    }

    public var queuedRenderJobs: [RenderJob] {
        Array(renderJobs.filter { $0.status == .queued }.reversed())
    }

    /// Runs queued jobs one at a time in insertion order. Each job captures the
    /// sequence at the moment it starts, so edits between jobs are included.
    public func processRenderQueue() async {
        guard !isExporting else { return }
        while let next = queuedRenderJobs.first {
            await runJob(next.id)
        }
    }

    public func cancelExport() {
        if let id = currentRenderJobID {
            updateJob(id, persist: true) { current in
                current.status = .cancelled
                current.message = "已取消。"
            }
        }
        exporter?.cancel()
    }

    private func insertJob(_ job: RenderJob) {
        renderJobs.insert(job, at: 0)
        renderJobs = Array(renderJobs.prefix(20))
        renderJobStore.save(renderJobs)
    }

    private func runJob(_ id: UUID) async {
        guard !isExporting else { return }
        guard let job = renderJobs.first(where: { $0.id == id }),
              job.status == .queued || job.status == .exporting else {
            return
        }
        guard let sequence = currentSequence else {
            markFailed(id, message: "没有可导出的序列。")
            return
        }
        guard !assetURLs.isEmpty else {
            markFailed(id, message: "先导入真实视频，再导出成片。")
            return
        }
        updateJob(id, persist: true) { current in
            current.status = .exporting
            current.progress = 0
            current.message = nil
        }
        currentRenderJobID = id
        isExporting = true
        exportProgress = 0
        let exporter = SequenceExporter()
        self.exporter = exporter
        defer {
            isExporting = false
            currentRenderJobID = nil
            self.exporter = nil
            renderJobStore.save(renderJobs)
        }

        await runExport(
            job: job,
            sequence: sequence,
            url: job.url,
            preset: job.preset,
            exporter: exporter
        )
    }

    private func markFailed(_ id: UUID, message: String) {
        updateJob(id, persist: true) { current in
            current.status = .failed
            current.message = message
        }
        fail(message)
    }

// swiftlint:disable:next function_body_length
    private func runExport(
        job: RenderJob,
        sequence: Sequence,
        url: URL,
        preset: ExportPreset,
        exporter: SequenceExporter
    ) async {
        do {
            let plan = try CompositionPlan.make(sequence: sequence, in: project)
            let base = try preset.settings(
                outputURL: url,
                frameRate: project.frameRate
            )
            let settings = try ExportSettings(
                codec: base.codec,
                width: renderWidth ?? base.width,
                height: renderHeight ?? base.height,
                frameRate: project.frameRate,
                outputURL: url
            )
            let result = try await exporter.export(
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
            let loudnessSummary = result.loudness.map { report -> String in
                let integrated = report.integratedLoudness.isFinite
                    ? String(format: "%.1f LUFS", report.integratedLoudness)
                    : "—"
                let truePeak = report.truePeak.isFinite
                    ? String(format: "%.1f dBTP", report.truePeak)
                    : "—"
                return "成片响度 \(integrated) · 真峰值 \(truePeak)"
            }
            updateJob(job.id, persist: true) { current in
                current.status = .done
                current.progress = 1
                current.message = loudnessSummary
            }
            succeed(
                loudnessSummary.map { "已导出 \(url.lastPathComponent)（\($0)）。" }
                    ?? "已导出 \(url.lastPathComponent)。"
            )
        } catch {
            let cancelled = renderJobs.first(where: { $0.id == job.id })?
                .status == .cancelled
            if !cancelled {
                updateJob(job.id, persist: true) { current in
                    current.status = .failed
                    current.message = error.localizedDescription
                }
                fail("导出失败：\(error.localizedDescription)")
            }
        }
    }

    private func updateJob(
        _ id: UUID,
        persist: Bool = false,
        _ mutate: (inout RenderJob) -> Void
    ) {
        guard let index = renderJobs.firstIndex(where: { $0.id == id }) else {
            return
        }
        mutate(&renderJobs[index])
        if persist {
            renderJobStore.save(renderJobs)
        }
    }
}
