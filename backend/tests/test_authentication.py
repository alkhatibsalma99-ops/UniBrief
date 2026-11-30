import pytest

from fastapi.testclient import TestClient

from app.main import (
    app,
    get_db,
    get_current_user,
)

from test_file_roles import (
    db,
    user,
    project,
    protect_ai,
)


@pytest.fixture
def auth_client(db):

    def override_get_db():
        try:
            yield db
        finally:
            db.rollback()

    fastapi_app = app.app

    previous_overrides = (
        fastapi_app.dependency_overrides.copy()
    )

    fastapi_app.dependency_overrides[get_db] = (
        override_get_db
    )

    fastapi_app.dependency_overrides.pop(
        get_current_user,
        None,
    )

    try:
        with TestClient(app) as test_client:
            yield test_client

    finally:
        fastapi_app.dependency_overrides.clear()

        fastapi_app.dependency_overrides.update(
            previous_overrides
        )


@pytest.mark.parametrize(
    "endpoint",
    [
        "/me",
        "/projects",
    ],
)
def test_missing_token_is_rejected(
    auth_client, endpoint
):
    response = auth_client.get(endpoint)

    assert response.status_code == 401


@pytest.mark.parametrize(
    "token",
    [
        "invalid-token",
        "abc.def.ghi",
        "not-a-jwt",
    ],
)
def test_invalid_token_is_rejected(
    auth_client, token
):
    response = auth_client.get(
        "/projects",
        headers={
            "Authorization": f"Bearer {token}"
        },
    )

    assert response.status_code == 401


def test_empty_token_is_rejected(auth_client):

    response = auth_client.get(
        "/projects",
        headers={
            "Authorization": "Bearer"
        },
    )

    assert response.status_code == 401


def test_wrong_auth_scheme_is_rejected(
    auth_client
):
    response = auth_client.get(
        "/projects",
        headers={
            "Authorization": "Basic invalid"
        },
    )

    assert response.status_code == 401


def test_project_files_require_authentication(
    auth_client, project
):
    response = auth_client.get(
        f"/projects/{project.id}/files"
    )

    assert response.status_code == 401


def test_requirements_require_authentication(
    auth_client, project
):
    response = auth_client.get(
        f"/projects/{project.id}/requirements"
    )

    assert response.status_code == 401


def test_submission_results_require_authentication(
    auth_client, project
):
    response = auth_client.get(
        f"/projects/{project.id}/submission-results"
    )

    assert response.status_code == 401