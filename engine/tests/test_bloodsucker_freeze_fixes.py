from pathlib import Path
import re

REPO_ROOT = Path(__file__).resolve().parents[2]
BLOODSUCKER_CPP = REPO_ROOT / "engine/src/xrGame/ai/monsters/bloodsucker/bloodsucker.cpp"
CONTROL_RUN_ATTACK_CPP = REPO_ROOT / "engine/src/xrGame/ai/monsters/control_run_attack.cpp"
BASE_MONSTER_SCRIPT_CPP = REPO_ROOT / "engine/src/xrGame/ai/monsters/basemonster/base_monster_script.cpp"


def _extract_function_body(source: str, signature_pattern: str) -> str:
    match = re.search(signature_pattern, source)
    assert match is not None, f"Function not found: {signature_pattern}"
    start = source.index("{", match.end() - 1)
    depth = 0
    for i in range(start, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start : i + 1]
    raise AssertionError(f"Unclosed braces for: {signature_pattern}")


def test_bloodsucker_vampire_null_guards():
    src = BLOODSUCKER_CPP.read_text(encoding="cp1251", errors="replace")

    start_body = _extract_function_body(
        src, r"void\s+CAI_Bloodsucker::sendToStartVampire\s*\(\s*CActor\*\s+pA\s*\)\s*\{"
    )
    assert re.search(r"if\s*\(\s*!pA\s*\|\|\s*!Level\(\)\.Server\s*\)\s*return\s*;", start_body)
    assert re.search(r"if\s*\(\s*!e_who\s*\|\|\s*!e_who->owner\s*\)\s*return\s*;", start_body)

    stop_body = _extract_function_body(
        src, r"void\s+CAI_Bloodsucker::sendToStopVampire\s*\(\s*\)\s*\{"
    )
    assert re.search(
        r"if\s*\(\s*!CControlledActor::m_actor\s*\|\|\s*!Level\(\)\.Server\s*\)\s*return\s*;",
        stop_body,
    )
    assert re.search(r"if\s*\(\s*!e_who\s*\|\|\s*!e_who->owner\s*\)\s*return\s*;", stop_body)


def test_control_run_attack_always_notifies_end():
    src = CONTROL_RUN_ATTACK_CPP.read_text(encoding="cp1251", errors="replace")

    on_event = _extract_function_body(
        src, r"void\s+CControlRunAttack::on_event\s*\([^)]*\)\s*\{"
    )

    end_case_match = re.search(
        r"case\s+ControlCom::eventAnimationEnd\s*:(.*?)break\s*;",
        on_event,
        re.DOTALL,
    )
    assert end_case_match is not None
    assert re.search(
        r"\}\s*m_man->notify\s*\(\s*ControlCom::eventRunAttackEnd\s*,\s*0\s*\)\s*;",
        end_case_match.group(1),
    )

    start_case_match = re.search(
        r"case\s+ControlCom::eventAnimationStart\s*:(.*?)float\s+anim_time",
        on_event,
        re.DOTALL,
    )
    assert start_case_match is not None
    start_block = start_case_match.group(1)
    assert re.search(
        r"if\s*\(\s*blend\s*==\s*nullptr\s*\)\s*\{[^}]*m_man->notify\s*\(\s*ControlCom::eventRunAttackEnd\s*,\s*0\s*\)\s*;[^}]*return\s*;",
        start_block,
        re.DOTALL,
    )
    assert re.search(
        r"if\s*\(\s*!enemy\s*\)\s*\{[^}]*m_man->notify\s*\(\s*ControlCom::eventRunAttackEnd\s*,\s*0\s*\)\s*;[^}]*return\s*;",
        start_block,
        re.DOTALL,
    )


def test_base_monster_process_scripts_calls_scheduled_init():
    src = BASE_MONSTER_SCRIPT_CPP.read_text(encoding="cp1251", errors="replace")
    body = _extract_function_body(
        src, r"void\s+CBaseMonster::ProcessScripts\s*\(\s*\)\s*\{"
    )
    assert "anim().ScheduledInit" in body
    assert "anim().accel_deactivate" not in body
