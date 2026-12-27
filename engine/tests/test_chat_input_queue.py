from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
XR_INPUT = ROOT / "src" / "xrEngine" / "Xr_input.cpp"
WNDPROC = ROOT / "src" / "xrEngine" / "Device_wndproc.cpp"
CHAT_WND = ROOT / "src" / "xrGame" / "ui" / "UIChatWnd.cpp"
GAME_LOG = ROOT / "src" / "xrGame" / "ui" / "UIGameLog.cpp"


def test_xr_input_fifo_queue_and_guards():
    text = XR_INPUT.read_text(encoding="utf-8", errors="replace")
    assert "std::array<KeyEvent, KB_QUEUE_CAP> s_kbQueue" in text
    assert "constexpr size_t KB_QUEUE_CAP = 256;" in text
    assert "bool s_dispatchingKeyboard = false;" in text
    assert "void clear_kb_queue()" in text
    assert "if (sc < 0 || sc >= COUNT_KB_BUTTONS)" in text
    assert "if (dik >= 0 && dik < COUNT_KB_BUTTONS)" in text
    assert "return !!old_KBState[dik];" in text
    assert "if (s_dispatchingKeyboard)" in text


def test_device_wndproc_ignores_key_repeat():
    text = WNDPROC.read_text(encoding="utf-8", errors="replace")
    idx = text.index("case SDL_EVENT_KEY_DOWN:")
    snippet = text[idx : idx + 200]
    assert "if (!Event.key.repeat)" in snippet
    assert "KeyboardButtonUpdate(Event.key.scancode, true)" in snippet


def test_chat_wnd_skips_empty_or_whitespace_commit():
    text = CHAT_WND.read_text(encoding="utf-8", errors="replace")
    idx = text.index("void CUIChatWnd::OnChatCommit")
    snippet = text[idx : idx + 450]
    assert "GetText()" in snippet
    assert "isspace" in snippet or "xr_strlen" in snippet
    assert "ChatSay" in snippet
    assert "HideDialog" in snippet


def test_game_log_chat_message_uses_string512():
    text = GAME_LOG.read_text(encoding="utf-8", errors="replace")
    idx = text.index("void CUIGameLog::AddChatMessage")
    snippet = text[idx : idx + 300]
    assert "string512 fullLine;" in snippet
    assert "string256 fullLine;" not in snippet
