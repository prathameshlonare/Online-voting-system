import importlib
import io
import json
import sys
from decimal import Decimal
from pathlib import Path
from unittest.mock import MagicMock, patch

import pytest
from botocore.exceptions import ClientError

LAMBDA_DIR = str(Path(__file__).resolve().parents[1] / "lambda")
if LAMBDA_DIR not in sys.path:
    sys.path.insert(0, LAMBDA_DIR)


def _load_module(name, monkeypatch, table_map=None, dynamo_client=None, s3_client=None):
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-1")
    monkeypatch.setenv("AWS_REGION", "us-east-1")
    monkeypatch.setenv("COGNITO_USER_POOL_ID", "us-east-1_TestPool")
    monkeypatch.setenv("COGNITO_APP_CLIENT_ID", "test-client-id")
    monkeypatch.setenv("CONFIG_TABLE_NAME", "Config")
    monkeypatch.setenv("VOTES_TABLE_NAME", "Votes")
    monkeypatch.setenv("CANDIDATES_TABLE_NAME", "Candidates")
    monkeypatch.setenv("S3_BUCKET_NAME", "test-attendance-bucket")
    monkeypatch.setenv("S3_ATTENDANCE_FILE_KEY", "attendance.csv")

    mock_resource = MagicMock()
    table_map = table_map or {}
    mock_resource.Table.side_effect = lambda t: table_map.get(t, MagicMock())
    mock_dynamo_client = dynamo_client or MagicMock()
    mock_s3 = s3_client or MagicMock()

    def client_factory(service_name, *args, **kwargs):
        if service_name == "dynamodb":
            return mock_dynamo_client
        if service_name == "s3":
            return mock_s3
        return MagicMock()

    jwks_resp = MagicMock()
    jwks_resp.json.return_value = {"keys": [{"kid": "kid-1", "alg": "RS256"}]}

    with patch("boto3.resource", return_value=mock_resource), \
         patch("boto3.client", side_effect=client_factory), \
         patch("requests.get", return_value=jwks_resp):
        if name in sys.modules:
            del sys.modules[name]
        mod = importlib.import_module(name)
    return mod


def _auth_event(body=None, token="Bearer valid.jwt.token"):
    event = {"headers": {"Authorization": token}}
    if body is not None:
        event["body"] = json.dumps(body)
    return event


def test_submit_vote_atomic_success(monkeypatch):
    config_table = MagicMock()
    config_table.get_item.return_value = {"Item": {"config_key": "electionStatus", "value": "RUNNING"}}
    dynamo_client = MagicMock()

    mod = _load_module("submitVote", monkeypatch, table_map={"Config": config_table}, dynamo_client=dynamo_client)
    monkeypatch.setattr(mod, "validate_user_token", lambda _: {"cognito:username": "stu1", "custom:student_id": "S101"})

    resp = mod.lambda_handler(
        _auth_event({"president_candidate_id": "P1", "secretary_candidate_id": "SEC1"}), None
    )

    assert resp["statusCode"] == 200
    dynamo_client.transact_write_items.assert_called_once()
    items = dynamo_client.transact_write_items.call_args.kwargs["TransactItems"]
    assert len(items) == 2
    assert all(i["Put"]["ConditionExpression"] == "attribute_not_exists(student_id)" for i in items)
    roles = {i["Put"]["Item"]["role_voted_for"]["S"] for i in items}
    assert roles == {"President", "Secretary"}


def test_submit_vote_duplicate_returns_409(monkeypatch):
    config_table = MagicMock()
    config_table.get_item.return_value = {"Item": {"config_key": "electionStatus", "value": "RUNNING"}}
    dynamo_client = MagicMock()
    dynamo_client.transact_write_items.side_effect = ClientError(
        {
            "Error": {"Code": "TransactionCanceledException", "Message": "Transaction cancelled"},
            "CancellationReasons": [{"Code": "ConditionalCheckFailed"}, {"Code": "None"}],
        },
        "TransactWriteItems",
    )

    mod = _load_module("submitVote", monkeypatch, table_map={"Config": config_table}, dynamo_client=dynamo_client)
    monkeypatch.setattr(mod, "validate_user_token", lambda _: {"cognito:username": "stu1", "custom:student_id": "S101"})

    resp = mod.lambda_handler(
        _auth_event({"president_candidate_id": "P1", "secretary_candidate_id": "SEC1"}), None
    )

    assert resp["statusCode"] == 409
    assert "already voted" in json.loads(resp["body"])["error"].lower()


def test_submit_vote_closed_election_returns_403(monkeypatch):
    config_table = MagicMock()
    config_table.get_item.return_value = {"Item": {"config_key": "electionStatus", "value": "STOPPED"}}
    dynamo_client = MagicMock()

    mod = _load_module("submitVote", monkeypatch, table_map={"Config": config_table}, dynamo_client=dynamo_client)
    monkeypatch.setattr(mod, "validate_user_token", lambda _: {"cognito:username": "stu1", "custom:student_id": "S101"})

    resp = mod.lambda_handler(
        _auth_event({"president_candidate_id": "P1", "secretary_candidate_id": "SEC1"}), None
    )

    assert resp["statusCode"] == 403
    dynamo_client.transact_write_items.assert_not_called()


def test_submit_vote_missing_auth_returns_401(monkeypatch):
    mod = _load_module("submitVote", monkeypatch)
    resp = mod.lambda_handler({"headers": {}, "body": "{}"}, None)
    assert resp["statusCode"] == 401


def test_submit_vote_missing_student_claim_returns_403(monkeypatch):
    config_table = MagicMock()
    config_table.get_item.return_value = {"Item": {"config_key": "electionStatus", "value": "RUNNING"}}
    mod = _load_module("submitVote", monkeypatch, table_map={"Config": config_table})
    monkeypatch.setattr(mod, "validate_user_token", lambda _: {"cognito:username": "stu1"})

    resp = mod.lambda_handler(
        _auth_event({"president_candidate_id": "P1", "secretary_candidate_id": "SEC1"}), None
    )
    assert resp["statusCode"] == 403


def test_check_eligibility_passes_and_fails_by_attendance(monkeypatch):
    config_table = MagicMock()
    config_table.get_item.side_effect = [
        {"Item": {"config_key": "electionStatus", "value": "RUNNING"}},
        {"Item": {"config_key": "threshold", "value": Decimal("75")}},
        {"Item": {"config_key": "electionStatus", "value": "RUNNING"}},
        {"Item": {"config_key": "threshold", "value": Decimal("75")}},
        {"Item": {"config_key": "electionStatus", "value": "RUNNING"}},
        {"Item": {"config_key": "threshold", "value": Decimal("75")}},
    ]
    csv_bytes = b"student_id,attendance_percentage\nS101,82%\nS102,60\n"
    s3_client = MagicMock()
    s3_client.get_object.side_effect = lambda **_: {"Body": io.BytesIO(csv_bytes)}

    mod = _load_module("checkEligibility", monkeypatch, table_map={"Config": config_table}, s3_client=s3_client)
    monkeypatch.setattr(mod.jwt, "get_unverified_headers", lambda _: {"kid": "kid-1"})
    monkeypatch.setattr(mod.jwk, "construct", lambda _: MagicMock(to_pem=lambda: b"pem"))

    # Eligible student
    monkeypatch.setattr(mod.jwt, "decode", lambda *a, **kw: {"cognito:username": "u1", "custom:student_id": "S101"})
    ok = json.loads(mod.lambda_handler(_auth_event(), None)["body"])
    assert ok["isEligible"] is True
    assert ok["attendancePercentage"] == 82.0

    # Below threshold
    monkeypatch.setattr(mod.jwt, "decode", lambda *a, **kw: {"cognito:username": "u2", "custom:student_id": "S102"})
    low = json.loads(mod.lambda_handler(_auth_event(), None)["body"])
    assert low["isEligible"] is False
    assert low["attendancePercentage"] == 60.0

    # Missing from CSV
    monkeypatch.setattr(mod.jwt, "decode", lambda *a, **kw: {"cognito:username": "u3", "custom:student_id": "S999"})
    missing = json.loads(mod.lambda_handler(_auth_event(), None)["body"])
    assert missing["isEligible"] is False
    assert missing["attendancePercentage"] is None


def test_check_eligibility_closed_election(monkeypatch):
    config_table = MagicMock()
    config_table.get_item.return_value = {"Item": {"config_key": "electionStatus", "value": "NOT_STARTED"}}
    mod = _load_module("checkEligibility", monkeypatch, table_map={"Config": config_table})
    monkeypatch.setattr(mod.jwt, "get_unverified_headers", lambda _: {"kid": "kid-1"})
    monkeypatch.setattr(mod.jwk, "construct", lambda _: MagicMock(to_pem=lambda: b"pem"))
    monkeypatch.setattr(mod.jwt, "decode", lambda *a, **kw: {"cognito:username": "u1", "custom:student_id": "S101"})

    resp = mod.lambda_handler(_auth_event(), None)
    body = json.loads(resp["body"])
    assert resp["statusCode"] == 200
    assert body["isEligible"] is False
    assert "closed" in body["reason"].lower()


def test_get_election_status_public_and_fallback(monkeypatch):
    config_table = MagicMock()
    config_table.get_item.side_effect = [
        {"Item": {"config_key": "electionStatus", "value": "RUNNING"}},
        {},
    ]
    mod = _load_module("getElectionStatus", monkeypatch, table_map={"Config": config_table})

    r1 = mod.lambda_handler({"headers": {}}, None)
    r2 = mod.lambda_handler({"headers": {}}, None)
    assert json.loads(r1["body"]) == {"status": "RUNNING"}
    assert json.loads(r2["body"]) == {"status": "NOT_STARTED"}


def test_get_candidates_serializes_decimals(monkeypatch):
    candidates_table = MagicMock()
    candidates_table.scan.return_value = {
        "Items": [{"candidate_id": "C1", "name": "Alice", "votes": Decimal("12")}]
    }
    mod = _load_module("getCandidate", monkeypatch, table_map={"Candidates": candidates_table})

    resp = mod.lambda_handler({}, None)
    assert resp["statusCode"] == 200
    assert json.loads(resp["body"]) == [{"candidate_id": "C1", "name": "Alice", "votes": 12}]