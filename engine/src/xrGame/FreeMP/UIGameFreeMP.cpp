#include "stdafx.h"
#include "UIGameFreeMP.h"
#include "game_cl_freemp.h"

#include "../xrEngine/xr_input.h"
#include "../xrEngine/xr_level_controller.h"

#include "../xrUI/Widgets/UIStatic.h"
#include "../xrUI/UIXmlInit.h"

#include "Actor.h"
#include "Level.h"
#include "Spectator.h"
#include "MainMenu.h"
#include "GametaskManager.h" // COOP: npcfix3
#include "GameTask.h" // COOP: npcfix3

BOOL g_cl_draw_mp_statistic = FALSE;

// COOP: talk1 -- the listener mode of a client (ui/UITalkWnd.cpp)
extern void coop_talk_watch_tick();
extern void coop_talk_watch_abandon();

CUIGameFMP::CUIGameFMP()
{
	m_game = nullptr;
	m_game_objective = nullptr; // COOP: npcfix3
}

CUIGameFMP::~CUIGameFMP()
{
	coop_talk_watch_abandon(); // COOP: talk1 -- the level ends in the middle of a shared dialog: the FOV must not stay changed
}

void CUIGameFMP::Init(int stage)
{
	CUIXml uiXml;
	uiXml.Load(CONFIG_PATH, UI_PATH, "ui_game_fmp.xml");

	if (stage == 0)
	{
		//shared
		m_stats = new CUITextWnd();
		m_stats->SetAutoDelete(true);

		inherited::Init(stage);

		CUIXmlInit::InitWindow(uiXml, "global", 0, m_window);
		CUIXmlInit::InitTextWnd(uiXml, "stats", 0, m_stats);
	}
	else if (stage == 1)
	{
		//unique

	}
	else if (stage == 2)
	{
		//after
		inherited::Init(stage);
		m_window->AttachChild(m_stats);
	}
}

void CUIGameFMP::SetClGame(game_cl_GameState* g)
{
	inherited::SetClGame(g);
	m_game = smart_cast<game_cl_freemp*>(g);
	R_ASSERT(m_game);
}

bool CUIGameFMP::IR_UIOnKeyboardPress(int dik)
{
	if (inherited::IR_UIOnKeyboardPress(dik)) return true;
	if (Device.Paused()) return false;

	CInventoryOwner* pInvOwner = smart_cast<CInventoryOwner*>(Level().CurrentEntity());
	if (!pInvOwner)			return false;

	CEntityAlive* EA = smart_cast<CEntityAlive*>(Level().CurrentEntity());
	if (!EA || !EA->g_Alive())	return false;

	CActor* pActor = smart_cast<CActor*>(pInvOwner);
	if (!pActor)
		return false;

	if (!pActor->g_Alive())
		return false;

	switch (get_binded_action(dik))
	{
	case kACTIVE_JOBS:
	{
		if (!pActor->pda_disabled())
			ShowPdaMenu();
	} break;
	case kINVENTORY:
	{
		if (!pActor->inventory_disabled() && !pActor->CoopDowned()) // COOP: down1
			ShowActorMenu();
	} break;
	case kSCORES: // COOP: npcfix3 -- the active task while the key (Tab) is held, the same code as CUIGameSP::IR_UIOnKeyboardPress
	{
		if (pActor->pda_disabled())
			break;
		m_game_objective = AddCustomStatic("main_task", true);
		if (!m_game_objective)
			break;
		CGameTask* t1 = Level().GameTaskManager()->ActiveTask(eTaskTypeStoryline);
		CGameTask* t2 = Level().GameTaskManager()->ActiveTask(eTaskTypeAdditional);
		if (Level().GameTaskManager()->IsMultipleTask() && t1 && t2)
		{
			m_game_objective->m_static->TextItemControl()->SetTextST(t1->m_Title.c_str());
			SDrawStaticStruct* sm2 = AddCustomStatic("secondary_task", true);
			sm2->m_static->TextItemControl()->SetTextST(t2->m_Title.c_str());
		}
		else if (t1 || t2)
		{
			CGameTask* t = (t1) ? t1 : t2;
			m_game_objective->m_static->TextItemControl()->SetTextST(t->m_Title.c_str());
			SDrawStaticStruct* sm2 = AddCustomStatic("secondary_task", true);
			sm2->m_static->TextItemControl()->SetTextST(t->m_Description.c_str());
		}
		else
		{
			m_game_objective->m_static->TextItemControl()->SetTextST("st_no_active_task");
		}
	} break;
	default:
		break;
	}
	return false;
}

void CUIGameFMP::HideShownDialogs()
{
	inherited::HideShownDialogs();
}

void _BCL CUIGameFMP::OnFrame()
{
	inherited::OnFrame();

	coop_talk_watch_tick(); // COOP: talk1 -- a client listens to the dialog of the host (camera, text, end conditions)

	// COOP: show "Press Jump to start" while controlling CSpectator (until kJUMP spawns the actor)
	const bool show_press_jump =
		!Device.Paused() &&
		!(MainMenu() && MainMenu()->IsActive()) &&
		GameIndicatorsShown() &&
		!TopInputReceiver() &&
		smart_cast<CSpectator*>(Level().CurrentControlEntity()) != nullptr;

	if (show_press_jump)
	{
		if (!GetCustomStatic("mp_pressjump"))
		{
			if (SDrawStaticStruct* s = AddCustomStatic("mp_pressjump", true))
				s->m_static->TextItemControl()->SetTextST("mp_press_jump2start");
		}
	}
	else if (GetCustomStatic("mp_pressjump"))
	{
		RemoveCustomStatic("mp_pressjump");
	}

	// COOP: npcfix3 -- the task text lives while the key is held (CUIGameSP::OnFrame does the same)
	if (m_game_objective)
	{
		bool b_remove = false;
		int dik = get_action_dik(kSCORES, 0);
		if (dik && !pInput->iGetAsyncKeyState(dik))
			b_remove = true;
		dik = get_action_dik(kSCORES, 1);
		if (!b_remove && dik && !pInput->iGetAsyncKeyState(dik))
			b_remove = true;
		if (b_remove)
		{
			RemoveCustomStatic("main_task");
			RemoveCustomStatic("secondary_task");
			m_game_objective = nullptr;
		}
	}

	//g_cl_draw_mp_statistic &&

	if (g_cl_draw_mp_statistic && Level().game->local_player) // COOP: network statistics plate, hidden by default (console: cl_draw_mp_statistic 1)
	{
		IClientStatistic& stats = Level().GetStatistic();

		string1024 outstr;
		if (UseDirectPlay())
		{
			xr_sprintf(
				outstr,
				"ping: %u/%u\\n"
				"in/out: %.1f/%.2f KB/s\\n"
				"packets dropped: %u\\n"
				"packets retried: %u\\n",
			
				Level().game->local_player->ping,
				
				stats.getPing(),
				stats.getReceivedPerSec() / 1000.0f,
				stats.getSendedPerSec() / 1000.0f,
				stats.getDroppedCount(),
				stats.getRetriedCount()
			);
		}
		else
		{
			xr_sprintf(
				outstr,
				"ping: %u/%u\\n"
				"in/out: %.1f/%.2f KB/s\\n"
				"packets in/out: %.0f/%.0f\\n"
				"quality local: %.2f\\n"
				"quality remote: %.2f\\n",

				Level().game->local_player->ping,

				stats.getPing(),
				stats.getReceivedPerSec() / 1000.0f,
				stats.getSendedPerSec() / 1000.0f,
				stats.getPacketsInPerSec(),
				stats.getPacketsOutPerSec(),
				stats.getQualityLocal(),
				stats.getQualityRemote()
			);
		}

		m_stats->SetTextST(outstr);
		m_stats->Enable(true);
	}
	else if (m_stats->IsEnabled())
	{
		m_stats->SetTextST("");
		m_stats->Enable(false);
	}
}