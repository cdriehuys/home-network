#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = [
#     "b2sdk==2.13.6",
#     "boto3==1.44.22",
# ]
# ///
"""Set up and check the Backblaze B2 bucket and key that hold OpenTofu state.

The expected settings are the constants below. The script compares the real
bucket and keys with them and reports every difference.

Modes (run through `just b2-state-bucket`):

  --check        (default) Read-only. Report differences; exit 1 on any error.
  --apply        Create or fix the bucket and the state key, asking first.
  --replace-key  Delete the state key and make a new one (for a leaked key).
  --test-key     Log in with the state key through the S3 API and check what
                 it can do, including whether conditional writes (the lock
                 file) work.

--check, --apply and --replace-key ask for a key that can list and write keys:
the account's master key. --test-key asks for the state key. Keys are only
read from the terminal. Nothing is saved to disk.

See docs/runbooks/b2-create-state-bucket.md and docs/systems/backblaze-b2.md.
"""

import argparse
import getpass
import sys
import uuid
from dataclasses import dataclass
from urllib.parse import urlparse

from b2sdk.v2 import (
    B2Api,
    EncryptionAlgorithm,
    EncryptionMode,
    EncryptionSetting,
    InMemoryAccountInfo,
    InMemoryCache,
)

BUCKET_NAME = "cdriehuys-homelab-tofu-state"
BUCKET_TYPE = "allPrivate"

# B2 keeps every version of a file. A version replaced by a newer upload, or
# hidden by a delete, counts as hidden; this removes it 90 days later.
LIFECYCLE_RULES = [
    {
        "fileNamePrefix": "",
        "daysFromHidingToDeleting": 90,
        "daysFromUploadingToHiding": None,
    }
]

ENCRYPTION = EncryptionSetting(
    mode=EncryptionMode.SSE_B2, algorithm=EncryptionAlgorithm.AES256
)

KEY_NAME = "opentofu-state"
# No deleteFiles. Through the S3 API, a DeleteObject without a version ID only
# hides the file, which writeFiles allows, so `tofu workspace delete` works.
# Without deleteFiles, a leaked key can't erase the old versions of the state.
KEY_CAPABILITIES = frozenset({"listBuckets", "listFiles", "readFiles", "writeFiles"})


@dataclass(frozen=True)
class Finding:
    level: str  # "error" or "warning"
    message: str


def _rules(rules) -> list[dict]:
    """Lifecycle rules without unset fields, so API output compares equal."""
    return sorted(
        ({k: v for k, v in rule.items() if v is not None} for rule in rules or []),
        key=lambda r: r.get("fileNamePrefix", ""),
    )


def bucket_findings(bucket) -> list[Finding]:
    """Compare a bucket (or None if it doesn't exist) with the expected settings."""
    if bucket is None:
        return [Finding("error", f"bucket {BUCKET_NAME} doesn't exist")]

    findings = []
    if bucket.type_ != BUCKET_TYPE:
        findings.append(
            Finding("error", f"bucket type is {bucket.type_}, expected {BUCKET_TYPE}")
        )
    if _rules(bucket.lifecycle_rules) != _rules(LIFECYCLE_RULES):
        findings.append(
            Finding(
                "error",
                f"lifecycle rules are {_rules(bucket.lifecycle_rules)}, "
                f"expected {_rules(LIFECYCLE_RULES)}",
            )
        )
    sse = bucket.default_server_side_encryption
    if sse.mode == EncryptionMode.UNKNOWN:
        findings.append(
            Finding("error", "can't read default encryption (key lacks readBucketEncryption?)")
        )
    elif sse.mode != ENCRYPTION.mode or sse.algorithm != ENCRYPTION.algorithm:
        findings.append(
            Finding(
                "error",
                f"default encryption is {sse.mode.value}/{getattr(sse.algorithm, 'value', None)}, "
                f"expected {ENCRYPTION.mode.value}/{ENCRYPTION.algorithm.value}",
            )
        )
    return findings


def state_key_findings(key) -> list[Finding]:
    """Differences between one state key and the expected settings."""
    findings = []
    caps = set(key.capabilities)
    extra = sorted(caps - KEY_CAPABILITIES)
    missing = sorted(KEY_CAPABILITIES - caps)
    if extra:
        findings.append(
            Finding("error", f"key {KEY_NAME} ({key.id_}) has extra capabilities: {', '.join(extra)}")
        )
    if missing:
        findings.append(
            Finding("error", f"key {KEY_NAME} ({key.id_}) lacks capabilities: {', '.join(missing)}")
        )
    if key.name_prefix:
        findings.append(
            Finding("error", f"key {KEY_NAME} ({key.id_}) is limited to prefix {key.name_prefix!r}")
        )
    if key.expiration_timestamp_millis:
        findings.append(Finding("error", f"key {KEY_NAME} ({key.id_}) expires"))
    return findings


def key_findings(keys, bucket_id: str | None) -> list[Finding]:
    """Compare all of the account's keys with the expected state key.

    Keys limited to another bucket are ignored. Keys with no bucket limit can
    reach this bucket too: they are warnings, since the state is encrypted on
    the client.
    """
    findings = []
    state_keys = []
    for key in keys:
        if key.bucket_id is None:
            findings.append(
                Finding(
                    "warning",
                    f"key {key.key_name} ({key.id_}) isn't limited to a bucket, "
                    "so it can reach this one",
                )
            )
        elif key.bucket_id == bucket_id and key.key_name == KEY_NAME:
            state_keys.append(key)
        elif key.bucket_id == bucket_id:
            findings.append(
                Finding(
                    "error",
                    f"unexpected key {key.key_name} ({key.id_}) is limited to this bucket",
                )
            )

    if not state_keys:
        findings.append(Finding("error", f"no key {KEY_NAME} limited to this bucket"))
    if len(state_keys) > 1:
        ids = ", ".join(k.id_ for k in state_keys)
        findings.append(Finding("error", f"{len(state_keys)} keys named {KEY_NAME}: {ids}"))

    for key in state_keys:
        findings += state_key_findings(key)
    return findings


def print_findings(findings: list[Finding]) -> None:
    if not findings:
        print("OK: bucket and keys match the expected settings.")
    for f in findings:
        print(f"{f.level.upper()}: {f.message}")


def confirm(question: str) -> bool:
    return input(f"{question} [y/N] ").strip().lower() == "y"


def confirm_typed(question: str, expected: str) -> bool:
    answer = input(f"{question}\nType {expected!r} to continue: ").strip()
    return answer == expected


def login(purpose: str) -> B2Api:
    print(f"Log in with {purpose}.")
    key_id = input("Application key ID: ").strip()
    key = getpass.getpass("Application key: ").strip()
    # In-memory account info: b2sdk's default would save the session token
    # to ~/.b2_account_info.
    api = B2Api(InMemoryAccountInfo(), cache=InMemoryCache())
    api.authorize_account("production", key_id, key)
    return api


def get_bucket(api: B2Api):
    # Not get_bucket_by_name: once the name is cached (as create_bucket and
    # list_buckets do), it returns a Bucket with only the ID and name, and the
    # type, lifecycle rules and encryption at their empty defaults.
    buckets = api.list_buckets(bucket_name=BUCKET_NAME)
    return buckets[0] if buckets else None


def s3_endpoint(api: B2Api) -> str:
    return api.account_info.get_s3_api_url()


def check(api: B2Api) -> int:
    bucket = get_bucket(api)
    findings = bucket_findings(bucket)
    if bucket is not None:
        findings += key_findings(api.list_keys(), bucket.id_)
    print(f"Bucket {BUCKET_NAME}, S3 endpoint {s3_endpoint(api)}")
    print_findings(findings)
    return 1 if any(f.level == "error" for f in findings) else 0


def create_state_key(api: B2Api, bucket_id: str) -> None:
    key = api.create_key(
        capabilities=sorted(KEY_CAPABILITIES),
        key_name=KEY_NAME,
        bucket_id=bucket_id,
    )
    print()
    print("New state key. It's shown only this once: save it in the password")
    print('manager entry "Homelab OpenTofu state B2 key".')
    print(f"  Key ID:          {key.id_}")
    print(f"  Application key: {key.application_key}")
    print()


def delete_key(api: B2Api, key) -> bool:
    if not confirm_typed(
        f"Delete key {key.key_name} ({key.id_})? Anything using it stops working.",
        key.key_name,
    ):
        print("Skipped.")
        return False
    api.delete_key_by_id(key.id_)
    print(f"Deleted key {key.id_}.")
    return True


def apply(api: B2Api) -> int:
    bucket = get_bucket(api)
    if bucket is None:
        print(
            f"Bucket {BUCKET_NAME} doesn't exist. It will be created: {BUCKET_TYPE}, "
            f"lifecycle {LIFECYCLE_RULES}, encryption {ENCRYPTION.mode.value}."
        )
        if not confirm("Create it?"):
            return 1
        bucket = api.create_bucket(
            BUCKET_NAME,
            BUCKET_TYPE,
            lifecycle_rules=LIFECYCLE_RULES,
            default_server_side_encryption=ENCRYPTION,
        )
        print(f"Created bucket {BUCKET_NAME}.")
    else:
        differences = bucket_findings(bucket)
        if differences:
            print_findings(differences)
            if confirm_typed(
                "Change the existing bucket's settings to the expected ones?", BUCKET_NAME
            ):
                bucket = bucket.update(
                    bucket_type=BUCKET_TYPE,
                    lifecycle_rules=LIFECYCLE_RULES,
                    default_server_side_encryption=ENCRYPTION,
                    if_revision_is=bucket.revision,
                )
                print("Bucket updated.")
            else:
                print("Bucket left as it is.")

    keys = [k for k in api.list_keys() if k.bucket_id == bucket.id_]
    state_keys = [k for k in keys if k.key_name == KEY_NAME]
    others = [k for k in keys if k.key_name != KEY_NAME]

    # Keys can't be changed in B2: a wrong one is deleted and made again.
    for key in others:
        print(f"Key {key.key_name} ({key.id_}) is limited to this bucket but isn't expected.")
        delete_key(api, key)

    good = []
    for key in state_keys:
        wrong = state_key_findings(key)
        if wrong:
            print_findings(wrong)
            delete_key(api, key)
        else:
            good.append(key)
    if len(good) > 1:
        print(f"{len(good)} good {KEY_NAME} keys; keeping the first.")
        for key in good[1:]:
            delete_key(api, key)

    remaining = [
        k for k in api.list_keys() if k.bucket_id == bucket.id_ and k.key_name == KEY_NAME
    ]
    if not remaining:
        if confirm(f"Create key {KEY_NAME} limited to {BUCKET_NAME}?"):
            create_state_key(api, bucket.id_)

    print("Checking again:")
    return check(api)


def replace_key(api: B2Api) -> int:
    bucket = get_bucket(api)
    if bucket is None:
        print(f"Bucket {BUCKET_NAME} doesn't exist. Run --apply first.")
        return 1
    for key in api.list_keys():
        if key.bucket_id == bucket.id_ and key.key_name == KEY_NAME:
            if not delete_key(api, key):
                return 1
    create_state_key(api, bucket.id_)
    print("Update the password manager entry and any gitignored .env file that holds the old key.")
    return 0


def test_key() -> int:
    import boto3
    from botocore.config import Config
    from botocore.exceptions import ClientError

    # The S3 endpoint comes from logging in to the B2 API with the same key.
    api = login(f"the state key ({KEY_NAME})")
    endpoint = s3_endpoint(api)
    region = urlparse(endpoint).hostname.split(".")[1]
    s3 = boto3.client(
        "s3",
        endpoint_url=endpoint,
        region_name=region,
        aws_access_key_id=api.account_info.get_application_key_id(),
        aws_secret_access_key=api.account_info.get_application_key(),
        config=Config(
            request_checksum_calculation="when_required",
            response_checksum_validation="when_required",
        ),
    )
    # botocore sends Expect: 100-continue on uploads. When B2 answers that with
    # an error, its status line has no reason phrase ("HTTP/1.1 403 "), which
    # botocore drops, and the request fails with BadStatusLine and hides the
    # error. OpenTofu's Go SDK sends Expect only for bodies over 2 MB.
    def drop_expect(request, **kwargs):
        if "Expect" in request.headers:
            del request.headers["Expect"]

    s3.meta.events.register("before-sign.s3.PutObject", drop_expect)
    ok = True

    # The bucket limit comes from the B2 login. S3 ListBuckets can't check it:
    # B2 refuses it for a key limited to one bucket unless the key also has
    # listAllBucketNames, and OpenTofu doesn't need it.
    allowed_bucket = api.account_info.get_allowed().get("bucketName")
    if allowed_bucket == BUCKET_NAME:
        print(f"OK: the key is limited to {BUCKET_NAME}.")
    else:
        ok = False
        print(f"ERROR: the key is limited to {allowed_bucket}, expected {BUCKET_NAME}.")

    # OpenTofu lists objects to find workspaces.
    try:
        s3.list_objects_v2(Bucket=BUCKET_NAME, MaxKeys=1)
        print("OK: list objects.")
    except ClientError as e:
        ok = False
        print(f"ERROR: list objects failed: {e.response['Error']['Code']}.")

    key = f"_key-test/{uuid.uuid4()}"
    try:
        s3.put_object(Bucket=BUCKET_NAME, Key=key, Body=b"first")
        body = s3.get_object(Bucket=BUCKET_NAME, Key=key)["Body"].read()
    except ClientError as e:
        print(f"ERROR: write and read back failed: {e.response['Error']['Code']}.")
        return 1
    if body == b"first":
        print("OK: write and read back.")
    else:
        ok = False
        print(f"ERROR: read back {body!r}, expected b'first'.")

    # The lock file is written with If-None-Match: *, which must fail when the
    # file already exists.
    try:
        s3.put_object(Bucket=BUCKET_NAME, Key=key, Body=b"second", IfNoneMatch="*")
        print(
            "RESULT: conditional writes are NOT supported: a write with "
            "If-None-Match: * over an existing file succeeded. Don't use use_lockfile."
        )
    except ClientError as e:
        code = e.response["Error"]["Code"]
        status = e.response["ResponseMetadata"]["HTTPStatusCode"]
        if code == "PreconditionFailed":
            print(
                "RESULT: conditional writes are supported: a write with "
                "If-None-Match: * over an existing file failed with 412. use_lockfile works."
            )
        else:
            print(
                f"RESULT: conditional writes are NOT supported: a write with "
                f"If-None-Match: * failed with {status} {code}."
            )

    try:
        s3.delete_object(Bucket=BUCKET_NAME, Key=key)
        print("OK: delete without a version ID (hides the file) works without deleteFiles.")
    except ClientError as e:
        ok = False
        print(f"ERROR: delete without a version ID failed: {e.response['Error']['Code']}.")
    print(f"The test file {key} stays as hidden versions until the lifecycle rule removes it.")
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="report differences (default)")
    mode.add_argument("--apply", action="store_true", help="create or fix, asking first")
    mode.add_argument("--replace-key", action="store_true", help="delete and remake the state key")
    mode.add_argument("--test-key", action="store_true", help="test the state key through S3")
    args = parser.parse_args()

    if args.test_key:
        return test_key()
    api = login("the master key (or one that can list and write keys)")
    if args.apply:
        return apply(api)
    if args.replace_key:
        return replace_key(api)
    return check(api)


if __name__ == "__main__":
    sys.exit(main())
