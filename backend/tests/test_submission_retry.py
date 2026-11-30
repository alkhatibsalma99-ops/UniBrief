from unittest.mock import patch

from app.ai_service import check_submission_with_evidence
from app.submission_validator import validate_submission_results


PAGES = [
    {
        "page_number": 1,
        "text": (
            "The application supports user login. "
            "The application stores project files."
        ),
    }
]

REQUIREMENTS = [
    {
        "id": 1,
        "title": "User login",
        "description": "Implement user login.",
        "priority": "high",
    },
    {
        "id": 2,
        "title": "File storage",
        "description": "Store project files.",
        "priority": "high",
    },
]


def make_result(requirement_id, evidence):
    return {
        "requirement_id": requirement_id,
        "status": "fulfilled",
        "feedback": "Requirement implemented.",
        "source_page": 1,
        "source_evidence": evidence,
        "suggested_improvement": "",
    }


VALID_RESULT_1 = make_result(
    1,
    "The application supports user login.",
)

VALID_RESULT_2 = make_result(
    2,
    "The application stores project files.",
)

INVALID_RESULT_2 = make_result(
    2,
    "This quotation does not exist.",
)

UNKNOWN_RESULT = make_result(
    999,
    "The application supports user login.",
)


def make_report(results, requirements=None):
    return validate_submission_results(
        results=results,
        requirements=(
            REQUIREMENTS
            if requirements is None
            else requirements
        ),
        pages=PAGES,
    )


# TEST 1: ALL RESULTS VALID

def test_no_retry_when_all_results_valid():
    report = make_report([
        VALID_RESULT_1,
        VALID_RESULT_2,
    ])

    with patch(
        "app.ai_service._check_submission_once",
        return_value=report,
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is True
        assert mock_ai.call_count == 1


# TEST 2: RETRY INVALID EVIDENCE ONLY

def test_retry_only_invalid_requirement():
    initial_report = make_report([
        VALID_RESULT_1,
        INVALID_RESULT_2,
    ])

    retry_report = make_report(
        [VALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            retry_report,
        ],
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is True
        assert mock_ai.call_count == 2

        retry_requirements = (
            mock_ai.call_args_list[1]
            .kwargs["requirements"]
        )

        assert retry_requirements == [
            REQUIREMENTS[1]
        ]

        assert result["statistics"]["valid"] == 2


# TEST 3: SECOND RETRY SUCCEEDS

def test_second_retry_succeeds():
    initial_report = make_report([
        VALID_RESULT_1,
        INVALID_RESULT_2,
    ])

    failed_retry = make_report(
        [INVALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    successful_retry = make_report(
        [VALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            failed_retry,
            successful_retry,
        ],
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is True
        assert mock_ai.call_count == 3


# TEST 4: MAXIMUM RETRY LIMIT

def test_retry_limit_preserves_failed_status():
    initial_report = make_report([
        VALID_RESULT_1,
        INVALID_RESULT_2,
    ])

    failed_retry = make_report(
        [INVALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            failed_retry,
            failed_retry,
        ],
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is False
        assert mock_ai.call_count == 3

        assert (
            result["unvalidated_requirement_ids"]
            == [2]
        )


# TEST 5: MISSING REQUIREMENT

def test_retry_missing_requirement():
    initial_report = make_report([
        VALID_RESULT_1,
    ])

    retry_report = make_report(
        [VALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            retry_report,
        ],
    ):

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is True
        assert result["missing_requirement_ids"] == []


# TEST 6: DUPLICATE REQUIREMENT

def test_duplicate_requirement_is_retried():
    initial_report = make_report([
        VALID_RESULT_1,
        VALID_RESULT_2,
        VALID_RESULT_2,
    ])

    retry_report = make_report(
        [VALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            retry_report,
        ],
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is True
        assert result["duplicate_requirement_ids"] == []
        assert mock_ai.call_count == 2


# TEST 7: UNKNOWN REQUIREMENT REJECTED

def test_unknown_requirement_is_rejected():
    initial_report = make_report([
        VALID_RESULT_1,
        VALID_RESULT_2,
        UNKNOWN_RESULT,
    ])

    with patch(
        "app.ai_service._check_submission_once",
        return_value=initial_report,
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is False
        assert result["unknown_requirement_ids"] == [999]
        assert mock_ai.call_count == 1


# TEST 8: FINAL EVIDENCE REVALIDATION

def test_final_evidence_is_revalidated():
    initial_report = make_report([
        VALID_RESULT_1,
        INVALID_RESULT_2,
    ])

    retry_report = make_report(
        [VALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    retry_report["results"][0]["source_evidence"] = (
        "Invalid evidence after validation."
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            retry_report,
        ],
    ):

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is False
        assert result["statistics"]["valid"] == 1


# TEST 9: UNKNOWN ID IN RETRY

def test_unknown_id_in_retry_is_rejected():
    initial_report = make_report([
        VALID_RESULT_1,
        INVALID_RESULT_2,
    ])

    failed_retry = make_report(
        [VALID_RESULT_2, UNKNOWN_RESULT],
        [REQUIREMENTS[1]],
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            failed_retry,
            failed_retry,
        ],
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is False
        assert mock_ai.call_count == 3
        assert result["unvalidated_requirement_ids"] == [2]


# TEST 10: RECOVERY AFTER UNKNOWN ID

def test_recovery_after_unknown_id_in_retry():
    initial_report = make_report([
        VALID_RESULT_1,
        INVALID_RESULT_2,
    ])

    failed_retry = make_report(
        [VALID_RESULT_2, UNKNOWN_RESULT],
        [REQUIREMENTS[1]],
    )

    successful_retry = make_report(
        [VALID_RESULT_2],
        [REQUIREMENTS[1]],
    )

    with patch(
        "app.ai_service._check_submission_once",
        side_effect=[
            initial_report,
            failed_retry,
            successful_retry,
        ],
    ) as mock_ai:

        result = check_submission_with_evidence(
            pages=PAGES,
            requirements=REQUIREMENTS,
        )

        assert result["can_persist"] is True
        assert result["unknown_requirement_ids"] == []
        assert result["statistics"]["valid"] == 2
        assert mock_ai.call_count == 3
