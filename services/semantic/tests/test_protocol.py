import pytest

from semantic.protocol import (
    AnalyzeAssetRequest,
    PingResult,
    ProtocolError,
    SearchRequest,
    failure,
    parse_request,
    success,
)


def test_parses_analyze_request() -> None:
    request = parse_request(
        b'{"method":"analyze_asset","path":"/tmp/a.mov","asset_id":"a"}'
    )
    assert isinstance(request, AnalyzeAssetRequest)
    assert request.transcribe is True
    assert request.embed is True


def test_parses_search_request() -> None:
    request = parse_request(
        '{"method":"search","query":"城市夜景","top_k":3}'.encode()
    )
    assert isinstance(request, SearchRequest)
    assert request.top_k == 3
    assert request.exclude_asset_ids == []


def test_rejects_unknown_method() -> None:
    with pytest.raises(ProtocolError):
        parse_request(b'{"method":"explode"}')


def test_response_shapes() -> None:
    ok = success(PingResult(version="0.2.0"))
    assert ok.ok is True
    assert ok.result == {"version": "0.2.0"}
    bad = failure("not_found", "missing")
    assert bad.ok is False
    assert bad.error is not None
    assert bad.error.code == "not_found"
