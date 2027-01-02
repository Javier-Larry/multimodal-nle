"""Request dispatch for the semantic sidecar."""

from __future__ import annotations

from .analysis import AnalysisError, AnalyzerProtocol
from .diarization import DiarizationError, Diarizer, DiarizerProtocol
from .index import EmbeddingIndex
from .protocol import (
    AnalyzeAssetRequest,
    AnalyzeResult,
    DiarizationSegment,
    DiarizeRequest,
    DiarizeResult,
    PingRequest,
    PingResult,
    Request,
    Response,
    Scene,
    SearchMatch,
    SearchRequest,
    SearchResult,
    ShutdownRequest,
    StatusRequest,
    StatusResult,
    failure,
    success,
)


class SemanticService:
    def __init__(
        self,
        analyzer: AnalyzerProtocol,
        index: EmbeddingIndex,
        version: str,
        diarizer: DiarizerProtocol | None = None,
    ) -> None:
        self._analyzer = analyzer
        self._index = index
        self._version = version
        self._diarizer = diarizer if diarizer is not None else Diarizer()

    def handle(self, request: Request) -> tuple[Response, bool]:
        if isinstance(request, PingRequest):
            return success(PingResult(version=self._version)), False
        if isinstance(request, StatusRequest):
            return (
                success(
                    StatusResult(
                        version=self._version,
                        indexed_assets=self._index.asset_count,
                        indexed_scenes=self._index.scene_count,
                    )
                ),
                False,
            )
        if isinstance(request, ShutdownRequest):
            return Response(ok=True), True
        if isinstance(request, AnalyzeAssetRequest):
            return self._analyze(request), False
        if isinstance(request, SearchRequest):
            return self._search(request), False
        if isinstance(request, DiarizeRequest):
            return self._diarize(request), False
        return failure("invalid_request", f"unsupported method {request.method}"), False

    def _analyze(self, request: AnalyzeAssetRequest) -> Response:
        try:
            analysis = self._analyzer.analyze(request)
        except AnalysisError as error:
            return failure(error.code, error.message)
        if analysis.embeddings is not None:
            self._index.add(
                analysis.asset_id, analysis.scenes, analysis.embeddings
            )
        result = AnalyzeResult(
            asset_id=analysis.asset_id,
            path=analysis.path,
            duration=analysis.duration,
            transcript=analysis.transcript,
            scenes=[
                Scene(index=scene.index, start=scene.start, end=scene.end)
                for scene in analysis.scenes
            ],
            embedded_scenes=(
                0 if analysis.embeddings is None else int(analysis.embeddings.shape[0])
            ),
            whisper_model=analysis.whisper_model,
            embed_model=analysis.embed_model,
        )
        return success(result)

    def _search(self, request: SearchRequest) -> Response:
        try:
            vector = self._analyzer.text_embedding(request.query)
        except AnalysisError as error:
            return failure(error.code, error.message)
        matches = self._index.search(
            vector,
            top_k=request.top_k,
            exclude_asset_ids=set(request.exclude_asset_ids),
        )
        return success(
            SearchResult(
                query=request.query,
                matches=[
                    SearchMatch(
                        asset_id=match.asset_id,
                        scene_index=match.scene_index,
                        start=match.start,
                        end=match.end,
                        score=match.score,
                    )
                    for match in matches
                ],
            )
        )

    def _diarize(self, request: DiarizeRequest) -> Response:
        try:
            diarization = self._diarizer.diarize(request)
        except DiarizationError as error:
            return failure(error.code, error.message)
        return success(
            DiarizeResult(
                speakers=diarization.speakers,
                segments=[
                    DiarizationSegment(
                        start=segment.start,
                        end=segment.end,
                        speaker=segment.speaker,
                    )
                    for segment in diarization.segments
                ],
            )
        )
