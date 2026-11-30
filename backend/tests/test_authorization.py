import pytest

from app import models

from test_file_roles import (
    db,
    user,
    other_user,
    project,
    client,
    protect_ai,
    create_file,
    create_requirement,
)


# ==================================================
# FIXTURES
# ==================================================

@pytest.fixture
def foreign_project(db, other_user):

    record = models.Project(
        title="Private project",
        description="Another user's private data",
        user_id=other_user.id,
    )

    db.add(record)
    db.commit()
    db.refresh(record)

    return record


# ==================================================
# 01. PROJECT LIST ISOLATION
# ==================================================

def test_project_list_excludes_other_users(
    client, project, foreign_project
):

    response = client.get("/projects")

    assert response.status_code == 200

    project_ids = {
        item["id"]
        for item in response.json()
    }

    assert project.id in project_ids
    assert foreign_project.id not in project_ids


# ==================================================
# 02. UNAUTHORIZED PROJECT UPDATE
# ==================================================

def test_cannot_update_foreign_project(
    client, db, foreign_project
):

    project_id = foreign_project.id
    original_title = foreign_project.title

    response = client.patch(
        f"/projects/{project_id}",
        json={
            "title": "Unauthorized change"
        },
    )

    assert response.status_code in (403, 404)

    db.expire_all()

    saved = db.get(models.Project, project_id)

    assert saved is not None
    assert saved.title == original_title


# ==================================================
# 03. UNAUTHORIZED PROJECT DELETE
# ==================================================

def test_cannot_delete_foreign_project(
    client, db, foreign_project
):

    project_id = foreign_project.id

    response = client.delete(
        f"/projects/{project_id}"
    )

    assert response.status_code in (403, 404)

    db.expire_all()

    assert db.get(
        models.Project,
        project_id,
    ) is not None


# ==================================================
# 04. UNAUTHORIZED FILE LIST
# ==================================================

def test_cannot_read_foreign_files(
    client, db, foreign_project
):

    create_file(
        db,
        foreign_project,
        "requirements",
    )

    response = client.get(
        f"/projects/{foreign_project.id}/files"
    )

    assert response.status_code in (403, 404)


# ==================================================
# 05. UNAUTHORIZED PDF TEXT
# ==================================================

def test_cannot_read_foreign_pdf_text(
    client, db, foreign_project
):

    foreign_file = create_file(
        db,
        foreign_project,
        "requirements",
    )

    response = client.get(
        f"/projects/{foreign_project.id}/files/"
        f"{foreign_file.id}/text"
    )

    assert response.status_code in (403, 404)


# ==================================================
# 06. CROSS-PROJECT FILE ACCESS
# ==================================================

def test_cannot_access_foreign_file_using_own_project(
    client, db, project, foreign_project
):

    foreign_file = create_file(
        db,
        foreign_project,
        "requirements",
    )

    response = client.get(
        f"/projects/{project.id}/files/"
        f"{foreign_file.id}/text"
    )

    assert response.status_code in (403, 404)


# ==================================================
# 07. UNAUTHORIZED SUBMISSION RESULTS
# ==================================================

def test_cannot_read_foreign_submission_results(
    client, db, foreign_project
):

    requirements_file = create_file(
        db, foreign_project, "requirements"
    )

    submission_file = create_file(
        db, foreign_project, "submission"
    )

    requirement = create_requirement(
        db, foreign_project, requirements_file
    )

    result = models.SubmissionResult(
        project_id=foreign_project.id,
        file_id=submission_file.id,
        requirement_id=requirement.id,
        status="fulfilled",
        feedback="Private evaluation.",
    )

    db.add(result)
    db.commit()

    response = client.get(
        f"/projects/{foreign_project.id}/"
        "submission-results"
    )

    assert response.status_code in (403, 404)


# ==================================================
# 08. UNAUTHORIZED FINAL REPORT
# ==================================================

def test_cannot_read_foreign_final_report(
    client, db, foreign_project
):

    requirements_file = create_file(
        db, foreign_project, "requirements"
    )

    submission_file = create_file(
        db, foreign_project, "submission"
    )

    requirement = create_requirement(
        db, foreign_project, requirements_file
    )

    result = models.SubmissionResult(
        project_id=foreign_project.id,
        file_id=submission_file.id,
        requirement_id=requirement.id,
        status="fulfilled",
        feedback="Private report data.",
    )

    db.add(result)
    db.commit()

    response = client.get(
        f"/projects/{foreign_project.id}/submission/"
        f"{submission_file.id}/report"
    )

    assert response.status_code in (403, 404)


# ==================================================
# 09. CROSS-PROJECT REPORT ACCESS
# ==================================================

def test_cannot_read_foreign_report_using_own_project(
    client, db, project, foreign_project
):

    foreign_file = create_file(
        db,
        foreign_project,
        "submission",
    )

    response = client.get(
        f"/projects/{project.id}/submission/"
        f"{foreign_file.id}/report"
    )

    assert response.status_code in (403, 404)


# ==================================================
# 10. OWNER CAN ACCESS OWN FILES
# ==================================================

def test_owner_can_read_own_files(
    client, db, project
):

    own_file = create_file(
        db,
        project,
        "requirements",
    )

    response = client.get(
        f"/projects/{project.id}/files"
    )

    assert response.status_code == 200

    file_ids = {
        item["id"]
        for item in response.json()
    }

    assert own_file.id in file_ids