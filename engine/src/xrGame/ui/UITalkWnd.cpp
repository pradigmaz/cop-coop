#include "stdafx.h"
#include "UITalkWnd.h"

#include "UITalkDialogWnd.h"

#include "../Actor.h"
#include "../trade.h"
#include "UIGameSP.h"
#include "../PDA.h"
#include "../../xrServerEntities/character_info.h"
#include "../Level.h"

#include "../PhraseDialog.h"
#include "../PhraseDialogManager.h"

#include "../game_cl_base.h"
#include "../../xrEngine/string_table.h"
#include "../../xrEngine/CameraBase.h"
#include "../../xrUI/UIXmlInit.h"
#include "../../xrUI/Widgets/UI3tButton.h"

#include "EffectorDOF.h"
#include "ActorEffector.h"
#include "GamePersistent.h"
#include <map> // COOP: talk4
#include <set>

BOOL EnableTalkDof = true;

// COOP: talk1 -- Lua hooks (level_script.cpp)
extern void coop_talk_host_line(LPCSTR speaker, LPCSTR text, bool i_am);
extern void coop_talk_host_iconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name); // COOP: talk3
extern void coop_talk_host_end();
extern void coop_talk_client_pick(LPCSTR id); // COOP: talk4
extern void coop_talk_client_left(); // COOP: talk4
void coop_rtalk_reset(); // COOP: talk4
bool coop_rtalk_busy(u16 npc_id); // COOP: talk4
bool coop_rtalk_quiet = false; // COOP: talk4 -- true while the engine ends a talk of a client on the host: CInventoryOwner::StopTalk must NOT close the talk window of the host

CUITalkWnd::CUITalkWnd()
{
	m_pActor				= nullptr;

	m_pOurInvOwner			= nullptr;
	m_pOthersInvOwner		= nullptr;

	m_pOurDialogManager		= nullptr;
	m_pOthersDialogManager	= nullptr;

	ToTopicMode				();

	const static Fvector4 talkDof = EngineExternal().GetTalkDof();
	m_TalkDof.set(talkDof);

	const static float fovScale = EngineExternal().GetTalkFovScale();
	m_talkFovScale = fovScale;
	clamp(m_talkFovScale, 0.2f, 1.0f);

	InitTalkWnd				();
	m_bNeedToUpdateQuestions = false;
	b_disable_break			= false;
	m_coop_mirror			= false; // COOP: talk2
	m_coop_host_id			= 0;
	m_coop_remote			= false; // COOP: talk4
	m_coop_wait				= false;
	m_coop_wait_t			= 0;
}

CUITalkWnd::~CUITalkWnd()
{
}

void CUITalkWnd::InitTalkWnd()
{
	inherited::SetWndRect(Frect().set(0, 0, UI_BASE_WIDTH, UI_BASE_HEIGHT));

	UITalkDialogWnd			= new CUITalkDialogWnd();
	UITalkDialogWnd->SetAutoDelete(true);
	AttachChild				(UITalkDialogWnd);
	UITalkDialogWnd->m_pParent = this;
	UITalkDialogWnd->InitTalkDialogWnd();
}

void CUITalkWnd::InitTalkDialog()
{
	m_pActor = Actor();
	if (m_pActor != nullptr && !m_pActor->IsTalking())
	{
		return;
	}

	if (m_coop_mirror) // COOP: talk2 -- the mirror: both characters, an empty log, no dialog manager, no choices
	{
		CInventoryOwner* coop_host_io = nullptr;
		if (g_pGameLevel && m_coop_host_id)
		{
			if (CObject* coop_ho = Level().Objects.net_Find(m_coop_host_id))
				coop_host_io = smart_cast<CInventoryOwner*>(coop_ho);
		}
		m_pOurInvOwner = m_pActor->cast_inventory_owner();
		m_pOthersInvOwner = m_pActor->GetTalkPartner();
		m_pOurDialogManager = m_pOurInvOwner->cast_phrase_dialog_manager();
		m_pOthersDialogManager = m_pOthersInvOwner->cast_phrase_dialog_manager();
		m_pCurrentDialog.reset();
		UITalkDialogWnd->UICharacterInfoLeft.InitCharacter(coop_host_io ? coop_host_io : m_pOurInvOwner); // the host speaks: its portrait on the left
		UITalkDialogWnd->UICharacterInfoRight.InitCharacter(m_pOthersInvOwner);
		UITalkDialogWnd->ClearAll();
		UITalkDialogWnd->ClearQuestions();
		m_bNeedToUpdateQuestions = false;
		UITalkDialogWnd->mechanic_mode = m_coop_remote && m_pOthersInvOwner->SpecificCharacter().upgrade_mechanic(); // COOP: talk16 -- the button of a mechanic (Azot) reads "Upgrade", not "Trade"
		UITalkDialogWnd->SetOsoznanieMode(false);
		UITalkDialogWnd->Show();
		UITalkDialogWnd->UpdateButtonsLayout(!m_coop_remote, m_coop_remote && m_pOthersInvOwner->IsTradeEnabled()); // COOP: talk4 (a live talk may be left), talk11 (a live talk of a client may trade)
		return;
	}
	m_pOurInvOwner = m_pActor->cast_inventory_owner();
	m_pOthersInvOwner = m_pActor->GetTalkPartner();

	m_pOurDialogManager = m_pOurInvOwner->cast_phrase_dialog_manager();
	m_pOthersDialogManager = m_pOthersInvOwner->cast_phrase_dialog_manager();

	//имена собеседников
	UITalkDialogWnd->UICharacterInfoLeft.InitCharacter(m_pOurInvOwner);
	UITalkDialogWnd->UICharacterInfoRight.InitCharacter(m_pOthersInvOwner);


	//очистить лог сообщений
	UITalkDialogWnd->ClearAll();

	InitOthersStartDialog();
	NeedUpdateQuestions();
	Update();

	UITalkDialogWnd->mechanic_mode = m_pOthersInvOwner->SpecificCharacter().upgrade_mechanic();
	UITalkDialogWnd->SetOsoznanieMode(m_pOthersInvOwner->NeedOsoznanieMode());
	UITalkDialogWnd->Show();
	UITalkDialogWnd->UpdateButtonsLayout(b_disable_break, m_pOthersInvOwner->IsTradeEnabled());
}

void CUITalkWnd::InitOthersStartDialog()
{
	m_pOthersDialogManager->UpdateAvailableDialogs(m_pOurDialogManager);
	if(!m_pOthersDialogManager->AvailableDialogs().empty())
	{
		m_pCurrentDialog = m_pOthersDialogManager->AvailableDialogs().front();
		m_pOthersDialogManager->InitDialog(m_pOurDialogManager, m_pCurrentDialog);
		
		//сказать фразу
		AddAnswer(m_pCurrentDialog->GetPhraseText("0"), m_pOthersInvOwner->Name());
		m_pOthersDialogManager->SayPhrase(m_pCurrentDialog, "0");

		//если диалог завершился, перейти в режим выбора темы
		if(!m_pCurrentDialog || m_pCurrentDialog->IsFinished()) ToTopicMode();
	}
}

void CUITalkWnd::NeedUpdateQuestions()
{
	if (!m_coop_mirror) m_bNeedToUpdateQuestions = true; // COOP: talk4 (the mirror never rebuilds the choices by itself: a new info portion must not replace the list that the host sent)
}

void CUITalkWnd::UpdateQuestions()
{
	UITalkDialogWnd->ClearQuestions();

	//если нет активного диалога, то
	//режима выбора темы
	if(!m_pCurrentDialog)
	{
		m_pOurDialogManager->UpdateAvailableDialogs(m_pOthersDialogManager);
		for(u32 i=0; i< m_pOurDialogManager->AvailableDialogs().size(); ++i)
		{
			const DIALOG_SHARED_PTR& phrase_dialog	= m_pOurDialogManager->AvailableDialogs()[i];
			//if (phrase_dialog->GetPhraseCount() > 0)
			{
				SPhraseInfo phInfo;
				phInfo.sIconName = (phrase_dialog->GetPhrase("0"))->GetIconName();
				phInfo.bUseIconLtx = (phrase_dialog->GetPhrase("0"))->GetIconUsingLTX();
				phInfo.bFinalizer = (phrase_dialog->GetPhrase("0"))->IsFinalizer();

				AddQuestion(phrase_dialog->DialogCaption(), phrase_dialog->GetDialogID(), i, phInfo);
			}
		}
	}
	else
	{
		if(m_pCurrentDialog->IsWeSpeaking(m_pOurDialogManager))
		{
			//если в списке допустимых фраз только одна фраза пустышка, то просто
			//сказать (игрок сам не производит никаких действий)
			if( !m_pCurrentDialog->PhraseList().empty() && m_pCurrentDialog->allIsDummy() ){
				CPhrase* phrase = m_pCurrentDialog->PhraseList()[Random.randI(m_pCurrentDialog->PhraseList().size())];
				SayPhrase(phrase->GetID());
			};

			//выбор доступных фраз из активного диалога
			if( m_pCurrentDialog && !m_pCurrentDialog->allIsDummy() )
			{			
				int number = 0;
				for(PHRASE_VECTOR::const_iterator   it = m_pCurrentDialog->PhraseList().begin();
					it != m_pCurrentDialog->PhraseList().end();
					++it, ++number)
				{
					SPhraseInfo phInfo;
					CPhrase* phrase = *it;
					phInfo.bFinalizer = phrase->IsFinalizer();
					phInfo.sIconName = phrase->GetIconName();
					phInfo.bUseIconLtx = phrase->GetIconUsingLTX();
					AddQuestion(m_pCurrentDialog->GetPhraseText(phrase->GetID() ), phrase->GetID(), number, phInfo);
				}
			}
			else
				UpdateQuestions();
		}
	}
	m_bNeedToUpdateQuestions = false;

}

//////////////////////////////////////////////////////////////////////////

void CUITalkWnd::SendMessage(CUIWindow* pWnd, s16 msg, void* pData)
{
	if(pWnd == UITalkDialogWnd && msg == TALK_DIALOG_TRADE_BUTTON_CLICKED)
	{
		SwitchToTrade();
	}
	else if(pWnd == UITalkDialogWnd && msg == TALK_DIALOG_UPGRADE_BUTTON_CLICKED)
	{
		SwitchToUpgrade();
	}
	else if(pWnd == UITalkDialogWnd && msg == TALK_DIALOG_QUESTION_CLICKED)
	{
		AskQuestion();
	}
	inherited::SendMessage(pWnd, msg, pData);
}

//////////////////////////////////////////////////////////////////////////
void UpdateCameraDirection(CGameObject* pTo, bool isFocus)
{
	CCameraBase* cam = Actor()->cam_Active();

	Fvector target_pos;
	if (pTo->cast_inventory_owner()->GetFocusingOnNpc())
	{
		if (IKinematics* pk = PKinematics(pTo->Visual()))
			pk->LL_GetBoneWorldPosition(pk->LL_BoneID("bip01_head"), pTo->XFORM(), target_pos);
	}
	else
	{
		pTo->Center(target_pos);
		target_pos.y += pTo->Radius() * 0.5f;
	}

	Fvector target_dir;
	target_dir.sub(target_pos, cam->vPosition);
	target_dir.normalize();
	float p, h;
	target_dir.getHP(h, p);

	Fvector targ_angles = EulerYawPitchRollInertion({ cam->pitch , cam->yaw, 0.f }, { -p, -h, 0.f }, 0.5f, Device.fTimeDelta);
	cam->pitch = targ_angles.x;
	cam->yaw = targ_angles.y;
}

void CUITalkWnd::Update()
{
	//остановить разговор, если нужно
	if (g_actor && m_pActor && !m_pActor->IsTalking())
	{
		StopTalk();
	}
	else
	{
		CGameObject* pOurGO = m_pOurInvOwner != nullptr ? m_pOurInvOwner->cast_game_object() : nullptr;
		CGameObject* pOtherGO = m_pOthersInvOwner != nullptr ? m_pOthersInvOwner->cast_game_object() : nullptr;

		if (nullptr == pOurGO || nullptr == pOtherGO)
		{
			HideDialog();
		}
	}

	if (m_bNeedToUpdateQuestions)
	{
		UpdateQuestions();
	}

	inherited::Update();
	UpdateCameraDirection(m_pOthersInvOwner->cast_game_object(), m_pOthersInvOwner->GetFocusingOnNpc());
	UITalkDialogWnd->UpdateButtonsLayout(b_disable_break, m_pOthersInvOwner->IsTradeEnabled() && (!m_coop_mirror || m_coop_remote)); // COOP: talk2 (no trade in the shared mirror), talk11 (a live talk of a client may trade)

	if (playing_sound())
	{
		CGameObject* pOtherGO = m_pOthersInvOwner != nullptr ? m_pOthersInvOwner->cast_game_object() : nullptr;
		Fvector P = pOtherGO->Position();
		P.y += 1.8f;
		m_sound.set_position(P);
	}
}

void CUITalkWnd::Draw()
{
	inherited::Draw				();
}

void CUITalkWnd::Show(bool status)
{
	inherited::Show					(status);
	if(status)
	{
		InitTalkDialog				();

		if (m_pOthersInvOwner->GetFocusingOnNpc())
		{
			if (EnableTalkDof && !fsimilar(m_TalkDof.w, -1.0f))
			{
				m_pActor->Cameras().AddCamEffector(new CEffectorDOF(m_TalkDof, 0.0f));
			}

			g_fov = g_fov * m_talkFovScale;
		}
	}
	else
	{
		StopSnd						();
		UITalkDialogWnd->Hide		();

		if (!IsGameTypeSingle() && OnServer()) // COOP: talk1 -- the talk window of the host closed: the shared dialog is over
			coop_talk_host_end();

		if(m_pActor)
		{
			if (m_pOthersInvOwner->GetFocusingOnNpc())
			{
				g_fov = g_fov / m_talkFovScale;

				GamePersistent().RestoreEffectorDOF();
				m_pActor->Cameras().RemoveCamEffector(eCEDOF);
			}

			ToTopicMode					();

			if (m_pActor->IsTalking()) 
				m_pActor->StopTalk();

			m_pActor = nullptr;
		}
	}
}

bool  CUITalkWnd::TopicMode			() 
{
	return nullptr == m_pCurrentDialog.get();
}

void  CUITalkWnd::ToTopicMode		() 
{
	m_pCurrentDialog.reset();// = DIALOG_SHARED_PTR((CPhraseDialog*)nullptr);
}

void CUITalkWnd::AskQuestion()
{
	if (m_coop_mirror) { if (m_coop_remote) CoopRemoteAsk(); return; } // COOP: talk2, talk4 (a live talk: the click goes to the host)
	if(m_bNeedToUpdateQuestions) return;//quick dblclick:(
	shared_str					phrase_id;

	//игрок выбрал тему разговора
	if(TopicMode())
	{
		if ( (UITalkDialogWnd->m_ClickedQuestionID =="") ||
			(!m_pOurDialogManager->HaveAvailableDialog(UITalkDialogWnd->m_ClickedQuestionID)) ) 
		{

			string128	s;
			xr_sprintf		(s,"ID = [%s] of selected question is out of range of available dialogs ",UITalkDialogWnd->m_ClickedQuestionID.c_str());
			VERIFY2(FALSE, s);
		}

		m_pCurrentDialog = m_pOurDialogManager->GetDialogByID( UITalkDialogWnd->m_ClickedQuestionID);
		
		m_pOurDialogManager->InitDialog(m_pOthersDialogManager, m_pCurrentDialog);
		phrase_id = "0";
	}
	else
	{
		phrase_id = UITalkDialogWnd->m_ClickedQuestionID;
	}

	SayPhrase				(phrase_id);
	NeedUpdateQuestions		();
}

void CUITalkWnd::SayPhrase(const shared_str& phrase_id)
{

	AddAnswer(m_pCurrentDialog->GetPhraseText(phrase_id), m_pOurInvOwner->Name());
	m_pOurDialogManager->SayPhrase(m_pCurrentDialog, phrase_id);
	//если диалог завершился, перейти в режим выбора темы
	if(m_pCurrentDialog->IsFinished()) ToTopicMode();
}

void CUITalkWnd::AddQuestion(const shared_str& text, const shared_str& value, int number, SPhraseInfo phInfo)
{
	if(text.size() == 0)
		return;

	UITalkDialogWnd->AddQuestion(g_pStringTable->translate(text).c_str(), value.c_str(), number, phInfo);
}

void CUITalkWnd::AddAnswer(const shared_str& text, LPCSTR SpeakerName)
{
	//для пустой фразы вообще ничего не выводим
	if(text.size() == 0)
	{
		return;
	}
	PlaySnd			(text.c_str());

	bool i_am = (0 == xr_strcmp(SpeakerName, m_pOurInvOwner->Name()));
	if (!IsGameTypeSingle() && OnServer()) // COOP: talk1 -- the host: every line of the dialog goes to Lua (it sends it to the players who listen)
		coop_talk_host_line(SpeakerName, *g_pStringTable->translate(text), i_am);
	UITalkDialogWnd->AddAnswer(SpeakerName,*g_pStringTable->translate(text),i_am);
}

void CUITalkWnd::SwitchToTrade()
{
	if ( m_pOurInvOwner->IsTradeEnabled() && m_pOthersInvOwner->IsTradeEnabled() )
	{
		UITalkDialogWnd->Hide();
		if (CurrentGameUI())
		{
			CurrentGameUI()->StartTrade	(m_pOurInvOwner, m_pOthersInvOwner);
		}
		StopSnd();
	}
}

void CUITalkWnd::SwitchToUpgrade()
{
	if (CurrentGameUI() && m_pOurInvOwner->IsTradeEnabled() && m_pOthersInvOwner->IsTradeEnabled())
	{
		UITalkDialogWnd->Hide();
		CurrentGameUI()->StartUpgrade(m_pOurInvOwner, m_pOthersInvOwner);
	}
}

bool CUITalkWnd::OnKeyboardAction(int dik, EUIMessages keyboard_action)
{

	if (m_coop_mirror && keyboard_action == WINDOW_KEY_PRESSED && ((!m_coop_remote && (is_binded(kUSE, dik) || is_binded(kQUIT, dik))) || (!m_coop_remote && is_binded(kSPRINT_TOGGLE, dik)))) // COOP: talk4 (a live talk may be left), talk11 (no trade only in the shared mirror: in a live talk of a client the key opens the trade)
		return true; // COOP: talk2 -- the mirror cannot be closed, and it must not switch to trade
	if (keyboard_action==WINDOW_KEY_PRESSED)
	{
		if(is_binded(kUSE, dik) || is_binded(kQUIT, dik))
		{
			if(!b_disable_break)
			{
				HideDialog();
				return true;
			}
		}
		else if(is_binded(kSPRINT_TOGGLE, dik))
		{
            if (!m_pOthersInvOwner->NeedOsoznanieMode())
            {
                if (UITalkDialogWnd->mechanic_mode)
                    SwitchToUpgrade();
                else
                    SwitchToTrade();
                return true;
            }
		}
	}

	return inherited::OnKeyboardAction(dik,keyboard_action);
}

void CUITalkWnd::PlaySnd(LPCSTR text)
{
	u32 text_len = xr_strlen(text);
	
	// Very crude hack with check for maximum path size
	// Script result passes here not the text ID, but the fully localized variant
	if ( text_len == 0 || text_len >= _MAX_PATH)
	{
		return;
	}
	
	string_path	fn;
	
	LPCSTR path = "characters_voice\\dialogs\\";
	LPCSTR ext  = ".ogg";
	u32 tsize   = sizeof(fn) - xr_strlen(path) - xr_strlen(ext) - 1;
	if ( text_len > tsize )
	{
		text_len = tsize;
	}

	strncpy_s( fn, sizeof(fn), path, xr_strlen(path) );
	strncat_s( fn, sizeof(fn), text, text_len );
	strncat_s( fn, sizeof(fn), ext,  xr_strlen(ext) );

	//	strconcat( sizeof(fn), fn, "characters_voice\\dialogs\\", text2, ".ogg" );

	StopSnd();
	if (FS.exist("$game_sounds$", fn))
	{
		VERIFY(m_pActor);
		if (!m_pActor->OnDialogSoundHandlerStart(m_pOthersInvOwner, fn))
		{
			CGameObject* pOtherGO = m_pOthersInvOwner->cast_game_object();
			Fvector P = pOtherGO->Position();
			P.y += 1.8f;
			m_sound.create(fn, st_Effect, sg_SourceType);
			m_sound.play_at_pos(0, P);
		}
	}
}

void CUITalkWnd::StopSnd()
{
	if (m_pActor && m_pActor->OnDialogSoundHandlerStop(m_pOthersInvOwner)) return;

	if(m_sound._feedback()) 
		m_sound.stop	();
}

void CUITalkWnd::AddIconedMessage(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name)
{
	if (!IsGameTypeSingle() && OnServer() && !m_coop_mirror) // COOP: talk3 -- the host: the line "item received" etc. goes to the players who listen
		coop_talk_host_iconed(caption, text, texture_name, templ_name);
	UITalkDialogWnd->AddIconedAnswer(caption, text, texture_name, templ_name);
}

void CUITalkWnd::StopTalk()
{
	HideDialog();
}

void CUITalkWnd::Stop()
{
}

// ---- COOP: talk2 -- the MIRROR of the talk window on a client: the host talks to a story NPC, this machine shows the same window without the choices ----
// The actor and the NPC copy are both set "talking" (otherwise UpdateInventoryOwner ends it at once; it also blocks the input and the movement), then the normal talk window
// is shown in the mirror mode (CUITalkWnd::m_coop_mirror): the FOV scale, the blur, the camera on the head of the NPC and the lock of the mouse look are the window's own.
// The lines come from Lua as plain translated strings (coop_talk_line). Esc is ignored (Level_input.cpp), the window closes with the end message of the host.
namespace
{
	bool		g_cw_on = false;
	u16			g_cw_npc = 0;
	u16			g_cw_host = 0;
	u32			g_cw_ping = 0;
	bool		g_cw_remote = false; // COOP: talk4 -- the mirror is a live talk with an ordinary NPC (class B)
	bool		g_cw_remote_next = false;
	bool		g_cw_hm = false; // COOP: talk20 -- this mirror is on the HOST: the NPC talks to another player, the host only listens
	bool		g_cw_hm_next = false;
	std::set<u16> g_rt_busy; // CLIENT: the NPC that the host reports as busy
	const u32	COOP_WATCH_TIMEOUT = 8000; // ms without a heartbeat of the host: the dialog is over (the host crashed / the end message was lost)
}

bool coop_talk_watch_active()
{
	return g_cw_on;
}

// the id of the host's player object (the left portrait of the window); set by Lua before coop_talk_watch_begin
void coop_talk_set_host(u16 host_id)
{
	g_cw_host = host_id;
}

// the minimal clean-up: touches no objects (the level may be going away)
void coop_talk_watch_abandon()
{
	g_cw_on = false;
	g_cw_remote = false; // COOP: talk4
	g_cw_hm = false; // COOP: talk20
	coop_rtalk_reset(); // COOP: talk4 -- the host's talks of the clients and the busy marks: the level goes away
}

void coop_talk_watch_end()
{
	if (!g_cw_on)
		return;
	const u16 npc_id = g_cw_npc;
	const bool coop_was_remote = g_cw_remote; // COOP: talk4
	const bool coop_was_hm = g_cw_hm; // COOP: talk20
	g_cw_hm = false;
	g_cw_on = false;
	g_cw_remote = false;
	if (!g_pGameLevel)
		return;
	if (CUIGameCustom* ui = CurrentGameUI())
	{
		if (CUITalkWnd* w = ui->TalkMenu)
		{
			if (w->m_coop_mirror && w->IsShown())
				w->HideDialog(); // Show(false): the FOV and the blur come back, the actor stops talking
			w->m_coop_mirror = false;
			w->m_coop_remote = false; // COOP: talk4
			w->m_coop_wait = false;
		}
	}
	if (CActor* actor = Actor())
	{
		if (actor->IsTalking())
			actor->StopTalk();
	}
	CObject* o = coop_was_hm ? nullptr : Level().Objects.net_Find(npc_id); // COOP: talk20 -- on the host the NPC still talks to the player who leads the dialog
	if (o)
	{
		if (CInventoryOwner* io = smart_cast<CInventoryOwner*>(o))
		{
			if (io->IsTalking())
				io->StopTalk();
		}
	}
	if (coop_was_remote)
		coop_talk_client_left(); // COOP: talk4 -- Lua tells the host that this player has left (it does nothing when the host ended the talk itself)
}

bool coop_talk_watch_begin(u16 npc_id)
{
	const bool remote = g_cw_remote_next; // COOP: talk4 -- the live mirror of a talk with an ordinary NPC (class B)
	g_cw_remote_next = false;
	const bool host_mirror = g_cw_hm_next; // COOP: talk20
	g_cw_hm_next = false;
	if (IsGameTypeSingle() || OnServer() != host_mirror || !g_pGameLevel)
		return false;
	CActor* actor = Actor();
	CUIGameCustom* ui = CurrentGameUI();
	if (!actor || !actor->g_Alive() || actor->IsTalking() || !ui || !ui->TalkMenu)
		return false;
	CObject* o = Level().Objects.net_Find(npc_id);
	if (!o)
		return false;
	CInventoryOwner* npc = smart_cast<CInventoryOwner*>(o);
	CEntityAlive* npc_alive = smart_cast<CEntityAlive*>(o);
	if (!npc || !npc_alive || !npc_alive->g_Alive())
		return false;

	if (g_cw_on)
		coop_talk_watch_end();

	ui->HideShownDialogs(); // the inventory / the PDA of this player close: the talk window takes the input
	actor->StartTalk(npc);
	if (!host_mirror) // COOP: talk20 -- on the host the NPC keeps its partner
		npc->StartTalk(actor);

	g_cw_on = true;
	g_cw_hm = host_mirror; // COOP: talk20
	g_cw_npc = npc_id;
	g_cw_ping = Device.dwTimeGlobal;
	g_cw_remote = remote; // COOP: talk4

	CUITalkWnd* w = ui->TalkMenu;
	w->m_coop_mirror = true;
	w->m_coop_remote = remote; // COOP: talk4
	w->m_coop_wait = false;
	w->m_coop_host_id = remote ? 0 : g_cw_host; // COOP: talk4 (a live talk: the left portrait is this player, not the host)
	ui->StartTalk(!remote); // b_disable_break = true for the mirror of the host's dialog; false for a live talk (the player may leave), ShowDialog(true) -> Show(true) -> InitTalkDialog (mirror branch)
	if (!w->IsShown())
	{
		// another window kept the input: no mirror, give the talk state back
		w->m_coop_mirror = false;
		w->m_coop_remote = false;
		g_cw_on = false;
		g_cw_remote = false;
		if (actor->IsTalking())
			actor->StopTalk();
		g_cw_hm = false; // COOP: talk20
		if (!host_mirror && npc->IsTalking())
			npc->StopTalk();
		return false;
	}
	return true;
}

// COOP: talk20 -- the same mirror for the HOST while a client leads a story dialog
bool coop_talk_watch_begin_host(u16 npc_id)
{
	g_cw_hm_next = true;
	return coop_talk_watch_begin(npc_id);
}

// a heartbeat of the host arrived
void coop_talk_watch_ping()
{
	g_cw_ping = Device.dwTimeGlobal;
}

// one line of the dialog (the speaker and the text, both already translated by the host; i_am = the line of the host's player)
void coop_talk_mirror_line(LPCSTR speaker, LPCSTR text, bool i_am)
{
	g_cw_ping = Device.dwTimeGlobal;
	if (!g_cw_on || !g_pGameLevel)
		return;
	if (CUIGameCustom* ui = CurrentGameUI())
	{
		if (ui->TalkMenu && ui->TalkMenu->m_coop_mirror && ui->TalkMenu->IsShown())
			ui->TalkMenu->CoopMirrorLine(speaker, text, i_am);
	}
}

void CUITalkWnd::CoopMirrorLine(LPCSTR speaker, LPCSTR text, bool i_am)
{
	if (!text || !text[0])
		return;
	UITalkDialogWnd->AddAnswer(speaker ? speaker : "", text, i_am);
}

// COOP: talk3 -- an iconed line of the host's dialog ("item received") in the mirror window of a client
void CUITalkWnd::CoopMirrorIconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name)
{
	if (!text || !text[0])
		return;
	UITalkDialogWnd->AddIconedAnswer(caption ? caption : "", text, texture_name ? texture_name : "", (templ_name && templ_name[0]) ? templ_name : "iconed_answer_item");
}

void coop_talk_mirror_iconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name)
{
	g_cw_ping = Device.dwTimeGlobal;
	if (!g_cw_on || !g_pGameLevel)
		return;
	if (CUIGameCustom* ui = CurrentGameUI())
	{
		if (ui->TalkMenu && ui->TalkMenu->m_coop_mirror && ui->TalkMenu->IsShown())
			ui->TalkMenu->CoopMirrorIconed(caption, text, texture_name, templ_name);
	}
}

// COOP: talk3 -- the talk scale of the FOV while a coop talk window is shown and the NPC is focused (CActor::currentFOV applies it at every frame); 0 = nothing to do
float CUITalkWnd::CoopFovScale()
{
	if (!m_pOthersInvOwner || !m_pOthersInvOwner->GetFocusingOnNpc())
		return 0.f;
	return m_talkFovScale;
}

float coop_talk_fov_scale()
{
	if (IsGameTypeSingle())
		return 0.f;
	CUIGameCustom* ui = CurrentGameUI();
	if (!ui || !ui->TalkMenu || !ui->TalkMenu->IsShown())
		return 0.f;
	return ui->TalkMenu->CoopFovScale();
}

// every frame (CUIGameFMP::OnFrame): the end conditions (the camera is the window's own)
void coop_talk_watch_tick()
{
	if (!g_cw_on)
		return;
	CActor* actor = (g_pGameLevel) ? Actor() : nullptr;
	CObject* o = actor ? Level().Objects.net_Find(g_cw_npc) : nullptr;
	CInventoryOwner* io = o ? smart_cast<CInventoryOwner*>(o) : nullptr;
	CEntityAlive* ea = o ? smart_cast<CEntityAlive*>(o) : nullptr;
	CUIGameCustom* ui = actor ? CurrentGameUI() : nullptr;
	const bool shown = ui && ui->TalkMenu && ui->TalkMenu->IsShown();
	if (!actor || !io || !ea || !ea->g_Alive() || !actor->g_Alive() || !actor->IsTalking() || !shown || (Device.dwTimeGlobal - g_cw_ping) > COOP_WATCH_TIMEOUT)
		coop_talk_watch_end();
}

// CInventoryOwner::net_Destroy: the watched NPC is going away -> the mirror ends BEFORE the talk partner pointer of the actor dangles
void coop_talk_watch_owner_destroyed(CInventoryOwner* io)
{
	if (!g_cw_on || !io)
		return;
	CGameObject* go = io->cast_game_object();
	if (go && go->ID() == g_cw_npc)
		coop_talk_watch_end();
}

// ======================================================================================================================================
// COOP: talk4 -- CLASS B of M55: the talk of a CLIENT with an ordinary (not story) NPC.
//  * the window: the client opens the mirror window (talk2) in the LIVE mode (CUITalkWnd::m_coop_remote): the choices can be clicked, a click goes to the host (Lua),
//    the lines, the choices and the voice come back from the host. Trade and upgrade are not in this stage (their buttons are hidden).
//  * the logic: the HOST runs the dialog WITHOUT a window (SCoopRTalk below repeats the steps of CUITalkWnd::InitOthersStartDialog / UpdateQuestions / AskQuestion / SayPhrase)
//    between the NPC and the object of the client's actor on the host. The conditions and the actions of the phrases are the Lua of the game, so there is ONE truth (the host).
//    coop_talk.script puts db.actor = the client's actor around every call and carries the events (the queue of SCoopRTalk) to the client.
// ======================================================================================================================================
namespace
{
	const char RT_SEP = '\x01';

	struct SCoopRQ
	{
		shared_str	id;
		shared_str	text;
		shared_str	icon;
		bool		ltx;
		bool		fin;
		SCoopRQ() : ltx(false), fin(false) {}
	};

	struct SCoopRTalk
	{
		u16						npc_id;
		u16						pl_id;
		u16						logic_id;	// COOP: talk20 -- the actor that the phrases see (a story dialog led by a client: the host)
		DIALOG_SHARED_PTR		cur;	// the dialog in progress; empty = the choice of a topic
		xr_vector<xr_string>	events;	// for Lua: "L" i_am raw_text | "QC" | "Q" id raw_text icon ltx final | "QE"; the fields are separated by RT_SEP
		SCoopRTalk() : npc_id(0), pl_id(0), logic_id(0) {}
	};

	std::map<u16, SCoopRTalk*>	g_rt;				// HOST: the talks of the clients, by the id of the client's actor
	SCoopRTalk*					g_rt_cur = nullptr;	// HOST: the talk whose call is running now (CAI_PhraseDialogManager::AnswerPhrase asks for it)

	inline LPCSTR rt_cs(const shared_str& s) { return s.size() ? s.c_str() : ""; }

	void rt_ev(SCoopRTalk& s, LPCSTR kind, LPCSTR a = nullptr, LPCSTR b = nullptr, LPCSTR c = nullptr, LPCSTR d = nullptr, LPCSTR e = nullptr)
	{
		xr_string ev = kind;
		LPCSTR parts[5] = { a, b, c, d, e };
		for (int i = 0; i < 5 && parts[i]; ++i)
		{
			ev += RT_SEP;
			ev += parts[i];
		}
		s.events.push_back(ev);
	}

	bool rt_resolve(SCoopRTalk& s, CInventoryOwner*& npc, CInventoryOwner*& pl)
	{
		npc = nullptr;
		pl = nullptr;
		if (!g_pGameLevel)
			return false;
		CObject* on = Level().Objects.net_Find(s.npc_id);
		CObject* op = Level().Objects.net_Find(s.pl_id);
		CEntityAlive* ea = on ? smart_cast<CEntityAlive*>(on) : nullptr;
		CActor* pa = op ? smart_cast<CActor*>(op) : nullptr;
		CObject* ol = Level().Objects.net_Find(s.logic_id); // COOP: talk20
		CActor* la = ol ? smart_cast<CActor*>(ol) : nullptr;
		if (!ea || !pa || !la || !ea->g_Alive() || !pa->g_Alive() || !la->g_Alive())
			return false;
		npc = smart_cast<CInventoryOwner*>(on);
		pl = la->cast_inventory_owner();
		return npc && pl;
	}

	// the player says a phrase (CUITalkWnd::SayPhrase): its line goes to the client, then the NPC answers inside SayPhrase (CAI_PhraseDialogManager::AnswerPhrase -> coop_rtalk_on_answer)
	void rt_say(SCoopRTalk& s, CPhraseDialogManager* our, const shared_str& phrase_id)
	{
		LPCSTR t = s.cur->GetPhraseText(phrase_id);
		if (t && t[0])
			rt_ev(s, "L", "1", t);
		our->SayPhrase(s.cur, phrase_id);
		if (s.cur && s.cur->IsFinished())
			s.cur.reset();
	}

	// the choices for the player (CUITalkWnd::UpdateQuestions), sent as events
	void rt_questions(SCoopRTalk& s, CPhraseDialogManager* our, CPhraseDialogManager* others)
	{
		xr_vector<SCoopRQ> qs;
		for (int guard = 0; guard < 24; ++guard)
		{
			qs.clear();
			if (!s.cur)
			{
				our->UpdateAvailableDialogs(others);
				for (u32 i = 0; i < our->AvailableDialogs().size(); ++i)
				{
					const DIALOG_SHARED_PTR& d = our->AvailableDialogs()[i];
					CPhrase* p0 = d->GetPhrase("0");
					SCoopRQ q;
					q.id = d->GetDialogID();
					q.text = d->DialogCaption();
					q.icon = p0->GetIconName();
					q.ltx = p0->GetIconUsingLTX();
					q.fin = p0->IsFinalizer();
					if (q.text.size() == 0)
						continue; // the window ignores a choice without a text
					qs.push_back(q);
				}
				break;
			}
			if (!s.cur->IsWeSpeaking(our))
				break; // the NPC is to speak: no choices
			if (!s.cur->PhraseList().empty() && s.cur->allIsDummy())
			{
				// only a dummy phrase is offered: it is said by itself (the player does not choose)
				CPhrase* phrase = s.cur->PhraseList()[Random.randI(s.cur->PhraseList().size())];
				rt_say(s, our, phrase->GetID());
			}
			if (s.cur && !s.cur->allIsDummy())
			{
				for (PHRASE_VECTOR::const_iterator it = s.cur->PhraseList().begin(); it != s.cur->PhraseList().end(); ++it)
				{
					CPhrase* phrase = *it;
					SCoopRQ q;
					q.id = phrase->GetID();
					q.text = s.cur->GetPhraseText(phrase->GetID());
					q.icon = phrase->GetIconName();
					q.ltx = phrase->GetIconUsingLTX();
					q.fin = phrase->IsFinalizer();
					if (q.text.size() == 0)
						continue;
					qs.push_back(q);
				}
				break;
			}
			if (guard == 23)
				s.cur.reset(); // a dialog that does not end: back to the topics
		}
		rt_ev(s, "QC");
		for (u32 i = 0; i < qs.size(); ++i)
			rt_ev(s, "Q", rt_cs(qs[i].id), rt_cs(qs[i].text), rt_cs(qs[i].icon), qs[i].ltx ? "1" : "0", qs[i].fin ? "1" : "0");
		rt_ev(s, "QE");
	}

	// the start of the talk (CUITalkWnd::InitOthersStartDialog): the NPC greets, then the choices
	void rt_start(SCoopRTalk& s, CInventoryOwner* npc, CInventoryOwner* pl)
	{
		CPhraseDialogManager* our = pl->cast_phrase_dialog_manager();
		CPhraseDialogManager* others = npc->cast_phrase_dialog_manager();
		if (!our || !others)
			return;
		others->UpdateAvailableDialogs(our);
		if (!others->AvailableDialogs().empty())
		{
			s.cur = others->AvailableDialogs().front();
			others->InitDialog(our, s.cur);
			LPCSTR t = s.cur->GetPhraseText("0");
			if (t && t[0])
				rt_ev(s, "L", "0", t);
			others->SayPhrase(s.cur, "0");
			if (!s.cur || s.cur->IsFinished())
				s.cur.reset();
		}
		rt_questions(s, our, others);
	}

	// the player clicked a choice (CUITalkWnd::AskQuestion + SayPhrase). id = a topic (dialog id) or a phrase id; anything that is not offered is ignored
	void rt_pick(SCoopRTalk& s, CInventoryOwner* npc, CInventoryOwner* pl, LPCSTR id)
	{
		CPhraseDialogManager* our = pl->cast_phrase_dialog_manager();
		CPhraseDialogManager* others = npc->cast_phrase_dialog_manager();
		if (!our || !others)
			return;
		shared_str phrase_id;
		bool ok = false;
		if (id && id[0])
		{
			const shared_str sid(id);
			if (!s.cur)
			{
				if (our->HaveAvailableDialog(sid))
				{
					s.cur = our->GetDialogByID(sid);
					our->InitDialog(others, s.cur);
					phrase_id = "0";
					ok = true;
				}
			}
			else if (s.cur->IsWeSpeaking(our))
			{
				for (PHRASE_VECTOR::const_iterator it = s.cur->PhraseList().begin(); it != s.cur->PhraseList().end(); ++it)
				{
					if ((*it)->GetID() == sid)
					{
						phrase_id = sid;
						ok = true;
						break;
					}
				}
			}
		}
		if (ok)
			rt_say(s, our, phrase_id);
		rt_questions(s, our, others); // always: the client waits for a new list of choices
	}
}

// ---- HOST ----
bool coop_rtalk_busy(u16 npc_id);

// 0 = the talk started (the events wait for Lua: coop_rtalk_poll), 1 = busy, 2 = the NPC does not want to talk, 3 = not possible
int coop_rtalk_begin(u16 npc_id, u16 pl_id, u16 logic_id)
{
	if (IsGameTypeSingle() || !OnServer() || !g_pGameLevel)
		return 3;
	if (g_rt.find(pl_id) != g_rt.end())
		return 1;
	CObject* on = Level().Objects.net_Find(npc_id);
	CObject* op = Level().Objects.net_Find(pl_id);
	CInventoryOwner* npc = on ? smart_cast<CInventoryOwner*>(on) : nullptr;
	CEntityAlive* npc_alive = on ? smart_cast<CEntityAlive*>(on) : nullptr;
	CActor* pa = op ? smart_cast<CActor*>(op) : nullptr;
	if (!npc || !npc_alive || !pa || !npc_alive->g_Alive() || !pa->g_Alive() || pa == Actor())
		return 3;
	CInventoryOwner* pio = pa->cast_inventory_owner();
	if (!pio)
		return 3;
	CActor* la = pa; // COOP: talk20
	if (logic_id != u16(-1) && logic_id != pl_id)
	{
		CObject* ol = Level().Objects.net_Find(logic_id);
		la = ol ? smart_cast<CActor*>(ol) : nullptr;
		if (!la || !la->g_Alive())
			return 3;
	}
	CInventoryOwner* lio = la->cast_inventory_owner();
	if (!lio)
		return 3;
	if (npc->IsTalking() || pa->IsTalking() || coop_rtalk_busy(npc_id))
		return 1;
	if (!npc->IsTalkEnabled() || !npc->OfferTalk(pio))
		return 2;
	pa->StartTalk(npc);

	SCoopRTalk* s = new SCoopRTalk();
	s->npc_id = npc_id;
	s->pl_id = pl_id;
	s->logic_id = la->ID(); // COOP: talk20
	g_rt[pl_id] = s;
	g_rt_cur = s;
	coop_rtalk_quiet = true; // COOP: talk7 -- a stop_talk of a phrase action must not close the talk window of the host
	rt_start(*s, npc, lio); // COOP: talk20
	coop_rtalk_quiet = false;
	g_rt_cur = nullptr;
	return 0;
}

// the client clicked a choice
bool coop_rtalk_pick(u16 pl_id, LPCSTR id)
{
	std::map<u16, SCoopRTalk*>::iterator it = g_rt.find(pl_id);
	if (it == g_rt.end())
		return false;
	SCoopRTalk* s = it->second;
	CInventoryOwner* npc = nullptr;
	CInventoryOwner* pl = nullptr;
	if (!rt_resolve(*s, npc, pl))
		return false;
	g_rt_cur = s;
	coop_rtalk_quiet = true; // COOP: talk7
	rt_pick(*s, npc, pl, id);
	coop_rtalk_quiet = false;
	g_rt_cur = nullptr;
	return true;
}

// the next event for the client ("" = none)
LPCSTR coop_rtalk_poll(u16 pl_id)
{
	static xr_string out;
	out.clear();
	std::map<u16, SCoopRTalk*>::iterator it = g_rt.find(pl_id);
	if (it != g_rt.end() && !it->second->events.empty())
	{
		out = it->second->events.front();
		it->second->events.erase(it->second->events.begin());
	}
	return out.c_str();
}

// the talk is over (the client left / died / disconnected, the NPC died): the talk state of both goes away
void coop_rtalk_end(u16 pl_id)
{
	std::map<u16, SCoopRTalk*>::iterator it = g_rt.find(pl_id);
	if (it == g_rt.end())
		return;
	SCoopRTalk* s = it->second;
	g_rt.erase(it);
	if (g_rt_cur == s)
		g_rt_cur = nullptr;
	s->cur.reset();
	if (g_pGameLevel)
	{
		CObject* on = Level().Objects.net_Find(s->npc_id);
		CObject* op = Level().Objects.net_Find(s->pl_id);
		CInventoryOwner* ion = on ? smart_cast<CInventoryOwner*>(on) : nullptr;
		CInventoryOwner* iop = op ? smart_cast<CInventoryOwner*>(op) : nullptr;
		coop_rtalk_quiet = true; // COOP: talk4b
		if (ion && ion->IsTalking())
			ion->StopTalk();
		if (iop && iop->IsTalking())
			iop->StopTalk();
		coop_rtalk_quiet = false;
	}
	delete s;
}

// the NPC talks to somebody (a window of the host or a talk of a client)
bool coop_rtalk_busy(u16 npc_id)
{
	if (!g_pGameLevel)
		return false;
	for (std::map<u16, SCoopRTalk*>::const_iterator it = g_rt.begin(); it != g_rt.end(); ++it)
	{
		if (it->second->npc_id == npc_id)
			return true;
	}
	CObject* o = Level().Objects.net_Find(npc_id);
	CInventoryOwner* io = o ? smart_cast<CInventoryOwner*>(o) : nullptr;
	return io && io->IsTalking();
}

// CAI_PhraseDialogManager::AnswerPhrase: the NPC of a running talk of a client answers -> the line goes to the queue, not to the window of the host
bool coop_rtalk_on_answer(CInventoryOwner* speaker, LPCSTR raw_text)
{
	if (!g_rt_cur || !speaker)
		return false;
	CGameObject* go = speaker->cast_game_object();
	if (!go || go->ID() != g_rt_cur->npc_id)
		return false;
	if (raw_text && raw_text[0])
		rt_ev(*g_rt_cur, "L", "0", raw_text);
	return true;
}

// COOP: talk17 -- a line with an icon ("item received / lost", "money") that a script gives to the player of a talk run for a CLIENT (class B): AddIconedTalkMessage asks here first.
// The window of the HOST must not get it (it is not the talk of the host); the client shows it in its live window (event "I" -> coop_talk.script -> level.coop_talk_riconed).
bool coop_rtalk_iconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name)
{
	if (!g_rt_cur)
		return false;
	rt_ev(*g_rt_cur, "I", caption ? caption : "", text ? text : "", texture_name ? texture_name : "", templ_name ? templ_name : "");
	return true;
}

// CInventoryOwner::net_Destroy: an object of a talk goes away: the talk ends BEFORE the talk partner pointer of the other one dangles (Lua sees it and tells the client)
void coop_rtalk_owner_destroyed(CInventoryOwner* io)
{
	if (g_rt.empty() || !io)
		return;
	CGameObject* go = io->cast_game_object();
	if (!go)
		return;
	const u16 id = go->ID();
	std::map<u16, SCoopRTalk*>::iterator it = g_rt.begin();
	while (it != g_rt.end())
	{
		SCoopRTalk* s = it->second;
		if (s->npc_id != id && s->pl_id != id && s->logic_id != id) // COOP: talk20
		{
			++it;
			continue;
		}
		const u16 other_id = (s->npc_id == id) ? s->pl_id : s->npc_id;
		it = g_rt.erase(it);
		if (g_rt_cur == s)
			g_rt_cur = nullptr;
		s->cur.reset();
		if (CObject* o = Level().Objects.net_Find(other_id))
		{
			if (CInventoryOwner* other = smart_cast<CInventoryOwner*>(o))
			{
				coop_rtalk_quiet = true; // COOP: talk4b
				if (other->IsTalking())
					other->StopTalk();
				coop_rtalk_quiet = false;
			}
		}
		delete s;
	}
}

// the level goes away: forget everything without touching the objects
void coop_rtalk_reset()
{
	for (std::map<u16, SCoopRTalk*>::iterator it = g_rt.begin(); it != g_rt.end(); ++it)
	{
		it->second->cur.reset();
		delete it->second;
	}
	g_rt.clear();
	g_rt_cur = nullptr;
	g_rt_busy.clear();
}

// ---- both: is the NPC busy (the hint "Character is busy" under the crosshair, F) ----
bool coop_talk_npc_busy(u16 npc_id)
{
	if (IsGameTypeSingle() || !g_pGameLevel)
		return false;
	if (OnServer())
		return coop_rtalk_busy(npc_id);
	return g_rt_busy.find(npc_id) != g_rt_busy.end();
}

// ---- CLIENT ----
void coop_talk_set_busy(u16 npc_id, bool on)
{
	if (on)
		g_rt_busy.insert(npc_id);
	else
		g_rt_busy.erase(npc_id);
}

bool coop_talk_remote_active()
{
	return g_cw_on && g_cw_remote;
}

// the host started a talk of this player with an ordinary NPC: the live mirror window
bool coop_talk_remote_begin(u16 npc_id)
{
	g_cw_remote_next = true;
	const bool ok = coop_talk_watch_begin(npc_id);
	g_cw_remote_next = false;
	return ok;
}

namespace
{
	CUITalkWnd* coop_remote_wnd()
	{
		if (!g_cw_on || !g_cw_remote || !g_pGameLevel)
			return nullptr;
		CUIGameCustom* ui = CurrentGameUI();
		if (!ui || !ui->TalkMenu || !ui->TalkMenu->m_coop_remote || !ui->TalkMenu->IsShown())
			return nullptr;
		return ui->TalkMenu;
	}
}

void coop_talk_rline(bool i_am, LPCSTR raw_text)
{
	g_cw_ping = Device.dwTimeGlobal;
	if (CUITalkWnd* w = coop_remote_wnd())
		w->CoopRemoteLine(i_am, raw_text);
}

void coop_talk_rq_clear()
{
	g_cw_ping = Device.dwTimeGlobal;
	if (CUITalkWnd* w = coop_remote_wnd())
		w->CoopRemoteClearQuestions();
}

void coop_talk_rq_add(LPCSTR raw_text, LPCSTR id, int number, LPCSTR icon, bool icon_ltx, bool finalizer)
{
	if (CUITalkWnd* w = coop_remote_wnd())
		w->CoopRemoteAddQuestion(raw_text, id, number, icon, icon_ltx, finalizer);
}

void coop_talk_rq_done()
{
	if (CUITalkWnd* w = coop_remote_wnd())
		w->CoopRemoteQuestionsDone();
}

// COOP: talk17 -- the client: an iconed line of the host (event "I") in the live window
void coop_talk_riconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name)
{
	g_cw_ping = Device.dwTimeGlobal;
	if (CUITalkWnd* w = coop_remote_wnd())
		w->CoopMirrorIconed(caption, text, texture_name, templ_name);
}

void CUITalkWnd::CoopRemoteLine(bool i_am, LPCSTR raw_text)
{
	if (!raw_text || !raw_text[0] || !m_pOurInvOwner || !m_pOthersInvOwner)
		return;
	PlaySnd(raw_text); // the voice: characters_voice\dialogs\<text id>.ogg, as in solo (nothing if there is no such file)
	const shared_str shown = g_pStringTable->translate(raw_text);
	UITalkDialogWnd->AddAnswer(i_am ? m_pOurInvOwner->Name() : m_pOthersInvOwner->Name(), shown.c_str(), i_am);
}

void CUITalkWnd::CoopRemoteClearQuestions()
{
	UITalkDialogWnd->ClearQuestions();
}

void CUITalkWnd::CoopRemoteAddQuestion(LPCSTR raw_text, LPCSTR id, int number, LPCSTR icon, bool icon_ltx, bool finalizer)
{
	SPhraseInfo phInfo;
	phInfo.bFinalizer = finalizer;
	phInfo.sIconName = icon ? icon : "";
	phInfo.bUseIconLtx = icon_ltx;
	AddQuestion(raw_text ? raw_text : "", id ? id : "", number, phInfo);
}

void CUITalkWnd::CoopRemoteQuestionsDone()
{
	m_coop_wait = false;
}

// a click on a choice of the live mirror window: the host decides what happens (a click while the host has not answered yet is ignored; after 5 s the window lets go)
void CUITalkWnd::CoopRemoteAsk()
{
	if (m_coop_wait && (Device.dwTimeGlobal - m_coop_wait_t) < 5000)
		return;
	if (UITalkDialogWnd->m_ClickedQuestionID.size() == 0)
		return;
	m_coop_wait = true;
	m_coop_wait_t = Device.dwTimeGlobal;
	coop_talk_client_pick(UITalkDialogWnd->m_ClickedQuestionID.c_str());
}
