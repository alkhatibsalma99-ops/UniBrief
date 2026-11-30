from datetime import timedelta

import pytest

from app import models

from app.security import (
    hash_password,
    hash_refresh_token,
    decode_access_token,
    create_refresh_token,
    utc_now,
)

from test_file_roles import (
    db,
    user,
    other_user,
    project,
    protect_ai,
)

from test_authentication import auth_client


TEST_PASSWORD = "UniBriefTest123!"


# ==================================================
# HELPERS
# ==================================================

@pytest.fixture
def login_user(db, user):

    user.password_hash = hash_password(
        TEST_PASSWORD
    )

    db.commit()
    db.refresh(user)

    return user


def login(client, user):

    response = client.post(
        "/login",
        json={
            "email": user.email,
            "password": TEST_PASSWORD,
        },
    )

    assert response.status_code == 200, response.text

    return response.json()


def refresh(client, token):

    return client.post(
        "/refresh",
        json={
            "refresh_token": token,
        },
    )


def logout(client, token):

    return client.post(
        "/logout",
        json={
            "refresh_token": token,
        },
    )


def get_stored_token(db, token):

    db.expire_all()

    return (
        db.query(models.RefreshToken)
        .filter(
            models.RefreshToken.token_hash
            == hash_refresh_token(token)
        )
        .first()
    )


def auth_headers(token):

    return {
        "Authorization": f"Bearer {token}"
    }


# ==================================================
# 01. VALID LOGIN
# ==================================================

def test_valid_login(auth_client, login_user):

    data = login(auth_client, login_user)

    assert data["access_token"]
    assert data["refresh_token"]
    assert data["token_type"] == "bearer"

    payload = decode_access_token(
        data["access_token"]
    )

    assert payload is not None

    assert payload["sub"] == str(
        login_user.id
    )


# ==================================================
# 02. INVALID PASSWORD
# ==================================================

def test_invalid_password_is_rejected(
    auth_client, login_user
):

    response = auth_client.post(
        "/login",
        json={
            "email": login_user.email,
            "password": "WrongPassword123!",
        },
    )

    assert response.status_code == 401

    assert "access_token" not in response.json()
    assert "refresh_token" not in response.json()


# ==================================================
# 03. REFRESH TOKEN IS STORED AS HASH
# ==================================================

def test_refresh_token_stored_as_hash(
    auth_client, db, login_user
):

    data = login(auth_client, login_user)

    raw_token = data["refresh_token"]

    stored = get_stored_token(
        db, raw_token
    )

    assert stored is not None

    assert stored.token_hash == (
        hash_refresh_token(raw_token)
    )

    assert stored.token_hash != raw_token

    assert stored.user_id == login_user.id

    assert stored.revoked is False


# ==================================================
# 04. VALID REFRESH
# ==================================================

def test_valid_refresh(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    response = refresh(
        auth_client,
        data["refresh_token"],
    )

    assert response.status_code == 200

    refreshed = response.json()

    assert refreshed["access_token"]
    assert refreshed["refresh_token"]

    payload = decode_access_token(
        refreshed["access_token"]
    )

    assert payload is not None

    assert payload["sub"] == str(
        login_user.id
    )


# ==================================================
# 05. REFRESH TOKEN ROTATION
# ==================================================

def test_refresh_token_rotation(
    auth_client, db, login_user
):

    data = login(auth_client, login_user)

    old_token = data["refresh_token"]

    response = refresh(
        auth_client, old_token
    )

    assert response.status_code == 200

    new_token = response.json()[
        "refresh_token"
    ]

    assert new_token != old_token

    old_record = get_stored_token(
        db, old_token
    )

    new_record = get_stored_token(
        db, new_token
    )

    assert old_record is not None
    assert new_record is not None

    assert old_record.revoked is True
    assert new_record.revoked is False

    assert new_record.user_id == login_user.id


# ==================================================
# 06. OLD TOKEN REUSE
# ==================================================

def test_old_refresh_token_cannot_be_reused(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    old_token = data["refresh_token"]

    first = refresh(
        auth_client, old_token
    )

    assert first.status_code == 200

    second = refresh(
        auth_client, old_token
    )

    assert second.status_code == 401


# ==================================================
# 07. NEW TOKEN CAN BE REFRESHED
# ==================================================

def test_rotated_token_can_be_refreshed(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    first = refresh(
        auth_client,
        data["refresh_token"],
    )

    assert first.status_code == 200

    second_token = first.json()[
        "refresh_token"
    ]

    second = refresh(
        auth_client,
        second_token,
    )

    assert second.status_code == 200

    assert (
        second.json()["refresh_token"]
        != second_token
    )


# ==================================================
# 08. INVALID REFRESH TOKEN
# ==================================================

def test_invalid_refresh_token_is_rejected(
    auth_client
):

    response = refresh(
        auth_client,
        "invalid-refresh-token",
    )

    assert response.status_code == 401


# ==================================================
# 09. EXPIRED REFRESH TOKEN
# ==================================================

def test_expired_refresh_token_is_rejected(
    auth_client, db, login_user
):

    token = create_refresh_token()

    record = models.RefreshToken(
        user_id=login_user.id,
        token_hash=hash_refresh_token(token),
        created_at=utc_now()
        - timedelta(days=31),
        expires_at=utc_now()
        - timedelta(days=1),
        revoked=False,
    )

    db.add(record)
    db.commit()

    response = refresh(
        auth_client, token
    )

    assert response.status_code == 401


# ==================================================
# 10. REVOKED REFRESH TOKEN
# ==================================================

def test_revoked_refresh_token_is_rejected(
    auth_client, db, login_user
):

    data = login(auth_client, login_user)

    token = data["refresh_token"]

    stored = get_stored_token(
        db, token
    )

    stored.revoked = True

    db.commit()

    response = refresh(
        auth_client, token
    )

    assert response.status_code == 401


# ==================================================
# 11. LOGOUT REVOCATION
# ==================================================

def test_logout_revokes_refresh_token(
    auth_client, db, login_user
):

    data = login(auth_client, login_user)

    token = data["refresh_token"]

    response = logout(
        auth_client, token
    )

    assert response.status_code == 200

    stored = get_stored_token(
        db, token
    )

    assert stored is not None
    assert stored.revoked is True


# ==================================================
# 12. REFRESH AFTER LOGOUT
# ==================================================

def test_refresh_after_logout_is_rejected(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    token = data["refresh_token"]

    response = logout(
        auth_client, token
    )

    assert response.status_code == 200

    refreshed = refresh(
        auth_client, token
    )

    assert refreshed.status_code == 401


# ==================================================
# 13. REPEATED LOGOUT
# ==================================================

def test_repeated_logout_is_safe(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    token = data["refresh_token"]

    first = logout(
        auth_client, token
    )

    second = logout(
        auth_client, token
    )

    assert first.status_code == 200
    assert second.status_code == 200


# ==================================================
# 14. UNKNOWN TOKEN LOGOUT
# ==================================================

def test_unknown_token_logout_is_safe(
    auth_client
):

    response = logout(
        auth_client,
        "unknown-refresh-token",
    )

    assert response.status_code == 200


# ==================================================
# 15. ACCESS TOKEN AUTHENTICATION
# ==================================================

def test_access_token_authenticates_user(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    response = auth_client.get(
        "/me",
        headers=auth_headers(
            data["access_token"]
        ),
    )

    assert response.status_code == 200

    assert response.json()["id"] == (
        login_user.id
    )


# ==================================================
# 16. REFRESHED ACCESS TOKEN AUTHENTICATION
# ==================================================

def test_refreshed_access_token_authenticates_user(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    refreshed = refresh(
        auth_client,
        data["refresh_token"],
    )

    assert refreshed.status_code == 200

    response = auth_client.get(
        "/me",
        headers=auth_headers(
            refreshed.json()["access_token"]
        ),
    )

    assert response.status_code == 200

    assert response.json()["id"] == (
        login_user.id
    )


# ==================================================
# 17. REFRESH TOKEN IS NOT AN ACCESS TOKEN
# ==================================================

def test_refresh_token_cannot_access_api(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    response = auth_client.get(
        "/me",
        headers=auth_headers(
            data["refresh_token"]
        ),
    )

    assert response.status_code == 401


# ==================================================
# 18. ACCESS TOKEN IS NOT A REFRESH TOKEN
# ==================================================

def test_access_token_cannot_refresh_session(
    auth_client, login_user
):

    data = login(auth_client, login_user)

    response = refresh(
        auth_client,
        data["access_token"],
    )

    assert response.status_code == 401


# ==================================================
# 19. REAL JWT PROJECT ISOLATION
# ==================================================

def test_jwt_project_isolation(
    auth_client,
    db,
    login_user,
    other_user,
    project,
):

    foreign_project = models.Project(
        title="Private foreign project",
        description="Private data",
        user_id=other_user.id,
    )

    db.add(foreign_project)
    db.commit()
    db.refresh(foreign_project)

    data = login(auth_client, login_user)

    headers = auth_headers(
        data["access_token"]
    )

    response = auth_client.get(
        "/projects",
        headers=headers,
    )

    assert response.status_code == 200

    project_ids = {
        item["id"]
        for item in response.json()
    }

    assert project.id in project_ids

    assert foreign_project.id not in project_ids

    forbidden = auth_client.get(
        f"/projects/{foreign_project.id}/files",
        headers=headers,
    )

    assert forbidden.status_code == 404


# ==================================================
# 20. LOGOUT DOES NOT REVOKE OTHER USER TOKENS
# ==================================================

def test_logout_preserves_other_user_session(
    auth_client,
    db,
    login_user,
    other_user,
):

    other_user.password_hash = hash_password(
        TEST_PASSWORD
    )

    db.commit()

    first = login(
        auth_client, login_user
    )

    second = login(
        auth_client, other_user
    )

    response = logout(
        auth_client,
        first["refresh_token"],
    )

    assert response.status_code == 200

    first_record = get_stored_token(
        db,
        first["refresh_token"],
    )

    second_record = get_stored_token(
        db,
        second["refresh_token"],
    )

    assert first_record.revoked is True
    assert second_record.revoked is False

    refreshed = refresh(
        auth_client,
        second["refresh_token"],
    )

    assert refreshed.status_code == 200