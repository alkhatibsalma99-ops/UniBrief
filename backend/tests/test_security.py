from datetime import datetime, timedelta, timezone
import hashlib

import jwt

from app.security import (
    SECRET_KEY,
    ALGORITHM,
    ACCESS_TOKEN_EXPIRE_MINUTES,
    REFRESH_TOKEN_EXPIRE_DAYS,
    create_access_token,
    decode_access_token,
    create_refresh_token,
    hash_refresh_token,
    get_refresh_token_expiry,
    hash_password,
    verify_password,
    utc_now,
)


# ==================================================
# 01. VALID ACCESS TOKEN
# ==================================================

def test_valid_access_token():

    token = create_access_token({
        "sub": "123"
    })

    payload = decode_access_token(token)

    assert payload is not None
    assert payload["sub"] == "123"
    assert "exp" in payload


# ==================================================
# 02. ACCESS TOKEN EXPIRATION TIME
# ==================================================

def test_access_token_expiration_time():

    before = datetime.now(timezone.utc)

    token = create_access_token({
        "sub": "123"
    })

    after = datetime.now(timezone.utc)

    payload = decode_access_token(token)

    expiration = datetime.fromtimestamp(
        payload["exp"],
        tz=timezone.utc,
    )

    expected_duration = timedelta(
        minutes=ACCESS_TOKEN_EXPIRE_MINUTES
    )

    assert (
        before + expected_duration
        - timedelta(seconds=1)
        <= expiration
        <= after + expected_duration
    )


# ==================================================
# 03. EXPIRED ACCESS TOKEN
# ==================================================

def test_expired_access_token_is_rejected():

    token = jwt.encode(
        {
            "sub": "123",
            "exp": datetime.now(timezone.utc)
            - timedelta(minutes=5),
        },
        SECRET_KEY,
        algorithm=ALGORITHM,
    )

    assert decode_access_token(token) is None


# ==================================================
# 04. INVALID TOKEN
# ==================================================

def test_invalid_access_token_is_rejected():

    assert decode_access_token(
        "invalid-token"
    ) is None


# ==================================================
# 05. WRONG SIGNATURE
# ==================================================

def test_wrong_signature_is_rejected():

    token = jwt.encode(
        {
            "sub": "123",
            "exp": datetime.now(timezone.utc)
            + timedelta(minutes=10),
        },
        "different-test-secret-key-" * 3,
        algorithm=ALGORITHM,
    )

    assert decode_access_token(token) is None


# ==================================================
# 06. MANIPULATED TOKEN
# ==================================================

def test_manipulated_token_is_rejected():

    token = create_access_token({
        "sub": "123"
    })

    header, payload, signature = token.split(".")

    replacement = (
        "A" if signature[0] != "A" else "B"
    )

    manipulated_signature = (
        replacement + signature[1:]
    )

    manipulated_token = (
        f"{header}.{payload}."
        f"{manipulated_signature}"
    )

    assert decode_access_token(
        manipulated_token
    ) is None


# ==================================================
# 07. WRONG ALGORITHM
# ==================================================

def test_wrong_algorithm_is_rejected():

    token = jwt.encode(
        {
            "sub": "123",
            "exp": datetime.now(timezone.utc)
            + timedelta(minutes=10),
        },
        SECRET_KEY,
        algorithm="HS384",
    )

    assert decode_access_token(token) is None


# ==================================================
# 08. ORIGINAL DATA IS NOT MODIFIED
# ==================================================

def test_original_token_data_is_not_modified():

    data = {
        "sub": "123"
    }

    create_access_token(data)

    assert data == {
        "sub": "123"
    }


# ==================================================
# 09. REFRESH TOKEN GENERATION
# ==================================================

def test_refresh_token_generation():

    token = create_refresh_token()

    assert isinstance(token, str)
    assert len(token) >= 64


# ==================================================
# 10. REFRESH TOKENS ARE UNIQUE
# ==================================================

def test_refresh_tokens_are_unique():

    tokens = {
        create_refresh_token()
        for _ in range(100)
    }

    assert len(tokens) == 100


# ==================================================
# 11. REFRESH TOKEN HASHING
# ==================================================

def test_refresh_token_hashing():

    token = create_refresh_token()

    hashed = hash_refresh_token(token)

    expected = hashlib.sha256(
        token.encode("utf-8")
    ).hexdigest()

    assert hashed == expected
    assert hashed != token
    assert len(hashed) == 64


# ==================================================
# 12. DIFFERENT REFRESH TOKEN HASHES
# ==================================================

def test_different_refresh_token_hashes():

    first = create_refresh_token()
    second = create_refresh_token()

    assert (
        hash_refresh_token(first)
        != hash_refresh_token(second)
    )


# ==================================================
# 13. REFRESH TOKEN EXPIRATION
# ==================================================

def test_refresh_token_expiration():

    before = datetime.now(timezone.utc)

    expiry = get_refresh_token_expiry()

    after = datetime.now(timezone.utc)

    expected_duration = timedelta(
        days=REFRESH_TOKEN_EXPIRE_DAYS
    )

    assert (
        before + expected_duration
        <= expiry
        <= after + expected_duration
    )


# ==================================================
# 14. PASSWORD HASHING
# ==================================================

def test_password_is_hashed():

    password = "TestPassword123!"

    hashed = hash_password(password)

    assert hashed != password
    assert len(hashed) > 0


# ==================================================
# 15. CORRECT PASSWORD
# ==================================================

def test_correct_password_is_accepted():

    password = "TestPassword123!"

    hashed = hash_password(password)

    assert verify_password(
        password,
        hashed,
    ) is True


# ==================================================
# 16. WRONG PASSWORD
# ==================================================

def test_wrong_password_is_rejected():

    hashed = hash_password(
        "CorrectPassword123!"
    )

    assert verify_password(
        "WrongPassword123!",
        hashed,
    ) is False


# ==================================================
# 17. PASSWORD HASHES USE RANDOM SALTS
# ==================================================

def test_password_hashes_are_different():

    password = "TestPassword123!"

    first = hash_password(password)
    second = hash_password(password)

    assert first != second

    assert verify_password(password, first)
    assert verify_password(password, second)


# ==================================================
# 18. UTC TIME
# ==================================================

def test_utc_now_is_timezone_aware():

    current_time = utc_now()

    assert current_time.tzinfo is not None

    assert current_time.utcoffset() == timedelta(0)