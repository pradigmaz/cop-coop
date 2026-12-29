////////////////////////////////////////////////////////////////////////////
//	Module 		: UIActorMenu_script.cpp
//	Created 	: 18.04.2008
//	Author		: Evgeniy Sokolov
//	Description : UI ActorMenu script implementation
////////////////////////////////////////////////////////////////////////////

#include "stdafx.h"
#include "pch_script.h"
#include "UIActorMenu.h"
#include "UIGameCustom.h"

#include "../../xrUI/Widgets/UIWindow.h"
#include "UICellItemFactory.h"
#include "UIDragDropListEx.h"
#include "UIDragDropReferenceList.h"
#include "UICellCustomItems.h"

#include "../Actor.h"
#include "../inventory_item.h"
#include "UICellItem.h"
#include "../ai_space.h"
#include "../../xrScripts/script_engine.h"
#include "eatable_item.h"

#include "UIPdaWnd.h"
#include "../../xrUI/Widgets/UITabControl.h"
#include "UIInventoryUpgradeWnd.h"
#include "../../xrUI/Widgets/UI3tButton.h"
#include "UIMainIngameWnd.h"
#include "UIZoneMap.h"
#include "UIMotionIcon.h"
#include "UIHudStatesWnd.h"

#include "../InventoryBox.h"
#include "../Level.h" // COOP: talk17
#include "../script_game_object.h" // COOP: bunkB2u-inc
#include "../inventory_upgrade_manager.h" // COOP: bunkB2u-inc
#include "../inventory_upgrade.h" // COOP: bunkB2u-inc
#include "../inventory_upgrade_root.h" // COOP: bunkB2u-inc

using namespace luabind;

CUIActorMenu* GetActorMenu()
{
	return &CurrentGameUI()->ActorMenu();
}

CUIPdaWnd* GetPDAMenu()
{
	return &CurrentGameUI()->PdaMenu();
}

CUIMainIngameWnd* GetMainGameMenu()
{
	return CurrentGameUI()->UIMainIngameWnd;
}

u8 GrabMenuMode()
{
	return (u8)(CurrentGameUI()->ActorMenu().GetMenuMode());
}

void ActorMenuSetPartner_script(CUIActorMenu* menu, CScriptGameObject* GO)
{
	CInventoryOwner* io = GO->object().cast_inventory_owner();
	if (io)
		menu->SetPartner(io);
}

void ActorMenuSetInvbox_script(CUIActorMenu* menu, CScriptGameObject* GO)
{
	CInventoryBox* inv_box = GO->object().cast_inventory_box();
	if (inv_box)
	{
		menu->SetInvBox(inv_box);
	}
}

void ActorMenuSetActor_script(CUIActorMenu* menu, CScriptGameObject* GO)
{
	menu->SetActor(Actor()->cast_inventory_owner());
}

CScriptGameObject* ActorMenuGetPartner_script(CUIActorMenu* menu)
{
	CInventoryOwner* io = menu->GetPartner();
	if (io != nullptr)
	{
		CGameObject* GO = io->cast_game_object();
		return GO->lua_game_object();
	}

	return 0;
}

CScriptGameObject* ActorMenuGetInvbox_script(CUIActorMenu* menu)
{
	CInventoryBox* inv_box = menu->GetInvBox();
	if (inv_box)
	{
		CGameObject* GO = inv_box->cast_game_object();
		return GO->lua_game_object();
	}
	return (0);
}

CScriptGameObject* CUIActorMenu::GetCurrentItemAsGameObject()
{
	CGameObject* GO = CurrentIItem() != nullptr ? CurrentIItem()->cast_game_object() : nullptr;
	if (GO != nullptr)
	{
		return GO->lua_game_object();
	}

	return 0;
}

void CUIActorMenu::HighlightForEachInSlot(const luabind::functor<bool>& functor, u8 type, u16 slot_id)
{
	if (!functor)
		return;

	CUIDragDropListEx* slot_list = m_pInventoryBagList;
	switch (type)
	{
	case EDDListType::iActorBag:
		slot_list = m_pInventoryBagList;
		break;
	case EDDListType::iActorBelt:
		slot_list = m_pInventoryBeltList;
		break;
	case EDDListType::iActorSlot:
		slot_list = GetSlotList(slot_id);
		break;
	case EDDListType::iActorTrade:
		slot_list = m_pTradeActorBagList;
		break;
	case EDDListType::iDeadBodyBag:
		slot_list = m_pDeadBodyBagList;
		break;
	case EDDListType::iPartnerTrade:
		slot_list = m_pTradePartnerList;
		break;
	case EDDListType::iPartnerTradeBag:
		slot_list = m_pTradePartnerBagList;
		break;
	case EDDListType::iQuickSlot:
		slot_list = m_pQuickSlot;
		break;
	case EDDListType::iTrashSlot:
		slot_list = m_pTrashList;
		break;
	}

	if (!slot_list)
		return;

	u32 const cnt = slot_list->ItemsCount();
	for (u32 i = 0; i < cnt; ++i)
	{
		CUICellItem* ci = slot_list->GetItemIdx(i);
		PIItem item = (PIItem)ci->m_pData;
		if (!item)
			continue;

		if (functor(item->object().cast_game_object()->lua_game_object()) == false)
			continue;

		ci->m_select_armament = true;
	}

	m_highlight_clear = false;
}

// COOP: talk17 -- the old FreeMP repair (the cost asked from Kord's inventory_upgrades.how_much_repair, which is local in his script) exists only if that functor exists
static bool coop_client_has_repair_cost()
{
	luabind::functor<int> f;
	return ai().script_engine().functor("inventory_upgrades.how_much_repair", f);
}

void CUIActorMenu::TryRepairItem(CUIWindow* w, void* d)
{
	PIItem item = get_upgrade_item();
	if ( !item )
	{
		return;
	}
	if ( item->GetCondition() > 0.99f )
	{
		return;
	}
	
	// COOP: repair1 -- the HOST (the machine that runs the Lua of the NPCs) repairs through Cord's own functions below (can_repair_item / question_repair_item / effect_repair_item:
	// they know the price profile of every technician). The FreeMP branch asks for inventory_upgrades.how_much_repair, which Cord keeps local: fatal "Failed to get functor" at Azot
	// (log 2026-12-16). A client has no NPC dialogs yet (M55): its click is logged instead of a fatal.
	if (!IsGameTypeSingle() && !OnServer() && coop_client_has_repair_cost()) // COOP: talk17 -- without that functor a client takes the solo path below (question and check from Kord's functions; the effect is a request to the host)
	{
		LPCSTR item_name = item->m_section_id.c_str();
		luabind::functor<int> funct;
		if (!ai().script_engine().functor("inventory_upgrades.how_much_repair", funct))
		{
			Msg("! COOP: repair1: a client cannot repair yet (no functor <inventory_upgrades.how_much_repair>, M55), item = %s", item_name);
			return;
		}
		int cost = funct(item_name, item->GetCondition());
		NET_Packet P;
		CGameObject::u_EventGen(P, GE_GAME_EVENT, item->object().ID());
		P.w_u16(GAME_EVENT_MP_REPAIR);
		P.w_u16(item->object().ID());
		P.w_s32(cost);
		CGameObject::u_EventSend(P);
		return;
	}

	LPCSTR item_name = item->m_section_id.c_str();

	CEatableItem* EItm = item->cast_eatable_item();
	if (EItm)
	{
		bool allow_repair = !!READ_IF_EXISTS(pSettings, r_bool, item_name, "allow_repair", false);
		if (!allow_repair)
			return;
	}
	LPCSTR partner = m_pPartnerInvOwner ? m_pPartnerInvOwner->CharacterInfo().Profile().c_str() : Actor()->CharacterInfo().Profile().c_str();

	luabind::functor<bool> funct;
	R_ASSERT2(
		ai().script_engine().functor( "inventory_upgrades.can_repair_item", funct ),
		make_string<const char*>( "Failed to get functor <inventory_upgrades.can_repair_item>, item = %s", item_name )
		);
	bool can_repair = funct( item_name, item->GetCondition(), partner );

	luabind::functor<LPCSTR> funct2;
	R_ASSERT2(
		ai().script_engine().functor( "inventory_upgrades.question_repair_item", funct2 ),
		make_string<const char*>( "Failed to get functor <inventory_upgrades.question_repair_item>, item = %s", item_name )
		);
	LPCSTR question = funct2( item_name, item->GetCondition(), can_repair, partner );

	if(can_repair)
	{
		m_repair_mode = 1;
		CallMessageBoxYesNo( question );
	} 
	else
		CallMessageBoxOK( question );
}

void CUIActorMenu::TryDisassembleItem(CUIWindow* w, void* d)
{
	PIItem item = get_upgrade_item();
	if (!item)
		return;

	const char* partner = m_pPartnerInvOwner ? m_pPartnerInvOwner->CharacterInfo().Profile().c_str() : Actor()->CharacterInfo().Profile().c_str();

	luabind::functor<bool> funct;
	if (m_isCanDisassembleItem)
	{
		R_ASSERT2(
			ai().script_engine().functor(m_onCanDisassembleItem, funct),
			make_string<const char*>("Failed to get functor OnCanDisassembleItem, item = %s", item->m_section_id.c_str())
		);
	}
	else
	{
		Msg("! Trying to disassemble item [%s], but functor OnCanDisassembleItem isn't set!", item->m_section_id.c_str());
		return;
	}

	bool can_disassemble = funct(item->m_section_id.c_str(), item->GetCondition(), partner);

	luabind::functor<const char*> funct2;

	if (m_isQuestionDisassembleItem)
	{
		R_ASSERT2(
			ai().script_engine().functor(m_onQuestionDisassembleItem, funct2),
			make_string<const char*>("Failed to get functor OnQuestionDisassembleItem, item = %s", item->m_section_id.c_str())
		);
	}
	else
	{
		Msg("! Trying to disassemble item [%s], but functor OnQuestionDisassembleItem isn't set!", item->m_section_id.c_str());
		return;
	}

	const char* question = funct2(item->m_section_id.c_str(), item->GetCondition(), can_disassemble, partner);

	if (can_disassemble)
	{
		m_repair_mode = 2;
		CallMessageBoxYesNo(question);
	}
	else
		CallMessageBoxOK(question);
}

void CUIActorMenu::RepairEffect_CurItem()
{
	PIItem item = CurrentIItem();
	if (!item)
	{
		return;
	}
	if (!IsGameTypeSingle() && !OnServer())
	{
		// COOP: talk17 -- a client does not repair by itself: the HOST takes the money of this player and repairs the item (coop_talk.script, rtrepair); the window is refreshed by coop_repair_refresh
		luabind::functor<void> coop_f;
		if (ai().script_engine().functor("coop_talk.client_repair", coop_f))
			coop_f((int)item->object().ID());
		return;
	}

	LPCSTR item_name = item->m_section_id.c_str();

	luabind::functor<void> funct;
	R_ASSERT(ai().script_engine().functor("inventory_upgrades.effect_repair_item", funct));
	funct(item_name, item->GetCondition());

	item->SetCondition(1.0f);
	// COOP: repair1 -- the server entity of the item must get the repair too (a player record, another player, a reconnect would see the old condition): the event the FreeMP repair
	// sends (xrServer_process_event.cpp GE_REPAIR_ITEM: sets m_fCondition and broadcasts).
	if (!IsGameTypeSingle())
	{
		NET_Packet coop_P;
		CGameObject::u_EventGen(coop_P, GE_REPAIR_ITEM, item->object().ID());
		CGameObject::u_EventSend(coop_P);
	}
	UpdateConditionProgressBars();
	SeparateUpgradeItem();
	CUICellItem* itm = CurrentItem();

	if (itm)
	{
		itm->UpdateConditionProgressBar();
	}

	if (CWeapon* wpn = item->cast_weapon())
	{
		wpn->SetMisfireStatus(false);
		if (wpn->GetState() == CWeapon::eIdle)
		{
			wpn->SwitchState(CWeapon::eIdle);
		}
	}
}

void CUIActorMenu::PerformDisassemble()
{
	PIItem item = CurrentIItem();
	if (!item)
		return;

	const char* partner = m_pPartnerInvOwner ? m_pPartnerInvOwner->CharacterInfo().Profile().c_str() : Actor()->CharacterInfo().Profile().c_str();
	luabind::functor<void> funct;

	if (m_isEffectDisassemble)
	{
		R_ASSERT2(
			ai().script_engine().functor(m_onEffectDisassemble, funct),
			make_string<const char*>("Failed to get functor <onEffectDisassemble>, item = %s", item->m_section_id.c_str())
		);
	}
	else
	{
		Msg("! Trying to disassemble item [%s], but functor OnEffectDisassemble isn't set!", item->m_section_id.c_str());
		return;
	}
	funct(item->m_section_id.c_str(), item->GetCondition(), partner);

	m_pUpgradeWnd->set_info_cur_upgrade(nullptr);

	if (m_pUpgradeWnd->m_item != nullptr)
	{
		m_pUpgradeWnd->m_item->DetachAll();
		m_pUpgradeWnd->m_item->Show(false);
	}

	m_pUpgradeWnd->m_scheme_wnd->DetachAll();
	m_pUpgradeWnd->m_scheme_wnd->Show(false);

	m_pUpgradeWnd->m_btn_repair->Enable(false);
	m_pUpgradeWnd->m_btn_disassemble->Enable(false);

	m_pUpgradeWnd->m_inv_item = nullptr;

	SetCurrentItem(nullptr);
	item->object().DestroyObject();
}

// ---- COOP: talk17 ----
// HOST (level.coop_repair_item): the repair of an item of a client that the mechanic of a class-B talk did: condition 1 here and on the server entity; the event reaches every client
bool coop_repair_item(u16 item_id)
{
	if (IsGameTypeSingle() || !OnServer() || !g_pGameLevel)
		return false;
	CObject* o = Level().Objects.net_Find(item_id);
	PIItem item = o ? smart_cast<PIItem>(o) : nullptr;
	if (!item)
		return false;
	item->SetCondition(1.0f);
	NET_Packet P;
	CGameObject::u_EventGen(P, GE_REPAIR_ITEM, item->object().ID());
	CGameObject::u_EventSend(P);
	return true;
}

// COOP: bench1 (level.coop_item_condition): the workbench repairs in steps: any condition here, on the server entity and on every machine
bool coop_item_condition(u16 item_id, float condition)
{
	if (IsGameTypeSingle() || !OnServer() || !g_pGameLevel)
		return false;
	CObject* o = Level().Objects.net_Find(item_id);
	PIItem item = o ? smart_cast<PIItem>(o) : nullptr;
	if (!item)
		return false;
	clamp(condition, 0.0f, 1.0f);
	item->SetCondition(condition);
	NET_Packet P;
	CGameObject::u_EventGen(P, GE_REPAIR_ITEM, item->object().ID());
	P.w_float(condition);
	CGameObject::u_EventSend(P);
	return true;
}

// CLIENT (level.coop_repair_refresh): the host says the item is repaired; the bars of the window show it at once
void coop_repair_refresh(u16 item_id)
{
	if (IsGameTypeSingle() || OnServer() || !g_pGameLevel)
		return;
	CUIGameCustom* ui = CurrentGameUI();
	if (!ui)
		return;
	CUIActorMenu& menu = ui->ActorMenu();
	if (!menu.IsShown() || menu.GetMenuMode() != mmUpgrade)
		return;
	CObject* o = Level().Objects.net_Find(item_id);
	PIItem item = o ? smart_cast<PIItem>(o) : nullptr;
	if (!item)
		return;
	item->SetCondition(1.0f); // the event of the host says the same; this makes the bars right at once
	menu.UpdateConditionProgressBars();
}

// CInventoryOwner::net_Destroy: a trade / upgrade window that holds this object as its partner closes BEFORE the object goes away (the host left: every object is destroyed, the window
// kept a pointer to the NPC: "Pure virtual function call" in the log of the client, 2026-12-19). HYPOTHESIS: the dump of that crash was not available.
void coop_actor_menu_owner_destroyed(CInventoryOwner* io)
{
	if (!io || !g_pGameLevel || IsGameTypeSingle())
		return;
	CUIGameCustom* ui = CurrentGameUI();
	if (!ui)
		return;
	CUIActorMenu& menu = ui->ActorMenu();
	if (menu.IsShown() && menu.GetPartner() == io)
		menu.HideDialog();
}

// COOP: box1 -- CInventoryBox::net_Destroy: the window of a container closes BEFORE the box goes away, and forgets it (the pointer stays even after the window is closed).
// A fatal of a client (release v0.15.0): CheckDistance called a method of a destroyed box, its memory already belonged to the renderer.
void coop_actor_menu_box_destroyed(CInventoryBox* box)
{
	if (!box || !g_pGameLevel || IsGameTypeSingle())
		return;
	CUIGameCustom* ui = CurrentGameUI();
	if (!ui)
		return;
	extern xrCriticalSection ui_lock; // HUDManager.cpp
	xrCriticalSectionGuard coop_ui_guard(&ui_lock); // the window is updated by another thread
	CUIActorMenu& menu = ui->ActorMenu();
	if (menu.GetInvBox() != box)
		return;
	if (menu.IsShown())
	{
		Msg("! [coop] the box [%u] behind the open window is destroyed: the window is closed", u32(box->ID()));
		menu.HideDialog();
	}
	if (!menu.IsShown())
		menu.SetInvBox(nullptr);
}

bool CUIActorMenu::CanUpgradeItem( PIItem item )
{
	VERIFY( item );

	LPCSTR item_name = item->m_section_id.c_str();
	LPCSTR partner = m_pPartnerInvOwner ? m_pPartnerInvOwner->CharacterInfo().Profile().c_str() : Actor()->CharacterInfo().Profile().c_str();
	LPCSTR section = m_pPartnerInvOwner ? m_pPartnerInvOwner->cast_game_object()->cNameSect_str() : Actor()->cast_game_object()->cNameSect_str();
		
	luabind::functor<bool> funct; 
	R_ASSERT2(
		ai().script_engine().functor( "inventory_upgrades.can_upgrade_item", funct ),
		make_string<const char*>( "Failed to get functor <inventory_upgrades.can_upgrade_item>, item = %s, mechanic = %s", item_name, partner )
		);

	return funct( item_name, partner, section);
}

void CUIActorMenu::CurModeToScript()
{
	int mode = (int)m_currMenuMode;
	luabind::functor<void>	funct;
	R_ASSERT( ai().script_engine().functor( "actor_menu.actor_menu_mode", funct ) );
	funct( mode );
}

void CUIActorMenu::HighlightSectionInSlot(LPCSTR section, u8 type, u16 slot_id)
{
	CUIDragDropListEx* slot_list = m_pInventoryBagList;
	switch (type)
	{
	case EDDListType::iActorBag:
		slot_list = m_pInventoryBagList;
		break;
	case EDDListType::iActorBelt:
		slot_list = m_pInventoryBeltList;
		break;
	case EDDListType::iActorSlot:
		slot_list = GetSlotList(slot_id);
		break;
	case EDDListType::iActorTrade:
		slot_list = m_pTradeActorBagList;
		break;
	case EDDListType::iDeadBodyBag:
		slot_list = m_pDeadBodyBagList;
		break;
	case EDDListType::iPartnerTrade:
		slot_list = m_pTradePartnerList;
		break;
	case EDDListType::iPartnerTradeBag:
		slot_list = m_pTradePartnerBagList;
		break;
	case EDDListType::iQuickSlot:
		slot_list = m_pQuickSlot;
		break;
	case EDDListType::iTrashSlot:
		slot_list = m_pTrashList;
		break;
	}

	if (!slot_list)
		return;

	u32 const cnt = slot_list->ItemsCount();
	for (u32 i = 0; i < cnt; ++i)
	{
		CUICellItem* ci = slot_list->GetItemIdx(i);
		PIItem item = (PIItem)ci->m_pData;
		if (!item)
			continue;

		if (!strcmp(section, item->m_section_id.c_str()) == 0)
			continue;

		ci->m_select_armament = true;
	}

	m_highlight_clear = false;
}

#pragma optimize("s",on)
void CUIActorMenu::script_register(lua_State *L)
{
	module(L)
	[
		class_< enum_exporter<EDDListType> >("EDDListType")
			.enum_("EDDListType")
			[
				value("iActorBag", int(EDDListType::iActorBag)),
				value("iActorBelt", int(EDDListType::iActorBelt)),
				value("iActorSlot", int(EDDListType::iActorSlot)),
				value("iActorTrade", int(EDDListType::iActorTrade)),
				value("iDeadBodyBag", int(EDDListType::iDeadBodyBag)),
				value("iInvalid", int(EDDListType::iInvalid)),
				value("iPartnerTrade", int(EDDListType::iPartnerTrade)),
				value("iPartnerTradeBag", int(EDDListType::iPartnerTradeBag)),
				value("iQuickSlot", int(EDDListType::iQuickSlot)),
				value("iTrashSlot", int(EDDListType::iTrashSlot))
			],

			class_< CUIActorMenu, CUIDialogWnd, CUIWndCallback>("CUIActorMenu")
				.def(constructor<>())
				.def("get_drag_item", &CUIActorMenu::GetCurrentItemAsGameObject)
				.def("highlight_section_in_slot", &CUIActorMenu::HighlightSectionInSlot)
				.def("highlight_for_each_in_slot", &CUIActorMenu::HighlightForEachInSlot)
				.def("refresh_current_cell_item", &CUIActorMenu::RefreshCurrentItemCell)
				.def("UpdateConditionProgressBars", &CUIActorMenu::UpdateConditionProgressBars)
				.def("CallMessageBoxYesNo", &CUIActorMenu::CallMessageBoxYesNo)
				.def("CallMessageBoxOK", &CUIActorMenu::CallMessageBoxOK)
				.def("IsShown", &CUIActorMenu::IsShown)
				.def("ShowDialog", &CUIActorMenu::ShowDialog)
				.def("HideDialog", &CUIActorMenu::HideDialog)
				.def("ToSlot", &CUIActorMenu::ToSlotScript)
				.def("ToBelt", &CUIActorMenu::ToBeltScript)
				.def("SetMenuMode", &CUIActorMenu::SetMenuMode)
				.def("GetMenuMode", &CUIActorMenu::GetMenuMode)
				.def("GetPartner", &ActorMenuGetPartner_script)
				.def("GetInvBox", &ActorMenuGetInvbox_script)
				.def("SetPartner", &ActorMenuSetPartner_script)
				.def("SetInvBox", &ActorMenuSetInvbox_script)
				.def("SetActor", &ActorMenuSetActor_script),
				
			class_< CUIPdaWnd, CUIDialogWnd>("CUIPdaWnd")
				.def(constructor<>())
				.def("IsShown", &CUIPdaWnd::IsShown)
				.def("ShowDialog", &CUIPdaWnd::ShowDialog)
				.def("HideDialog", &CUIPdaWnd::HideDialog)
				.def("SetActiveSubdialog", &CUIPdaWnd::SetActiveSubdialog_script)
				.def("SetActiveDialog", &CUIPdaWnd::SetActiveDialog)
				.def("GetActiveDialog", &CUIPdaWnd::GetActiveDialog)
				.def("GetActiveSection", &CUIPdaWnd::GetActiveSection)
                .def("UsesPhysicalLayout", &CUIPdaWnd::UsesPhysicalLayout)
				// COP_ENGINE_PATCH: COP-ENG-153 - bounded existing-marker map focus.
				.def("FocusMapSpot", &CUIPdaWnd::FocusMapSpot)
				.def("GetTabControl", &CUIPdaWnd::GetTabControl),

				class_< CUIMainIngameWnd, CUIWindow>("CUIMainIngameWnd")
				.def(constructor<>())
				.def_readonly("UIStaticDiskIO", &CUIMainIngameWnd::UIStaticDiskIO)
				.def_readonly("UIStaticQuickHelp", &CUIMainIngameWnd::UIStaticQuickHelp)
				.def_readonly("UIMotionIcon", &CUIMainIngameWnd::UIMotionIcon)
				.def_readonly("UIZoneMap", &CUIMainIngameWnd::UIZoneMap)
				.def_readonly("m_ui_hud_states", &CUIMainIngameWnd::m_ui_hud_states)
				.def_readonly("m_ind_bleeding", &CUIMainIngameWnd::m_ind_bleeding)
				.def_readonly("m_ind_radiation", &CUIMainIngameWnd::m_ind_radiation)
				.def_readonly("m_ind_starvation", &CUIMainIngameWnd::m_ind_starvation)
				.def_readonly("m_ind_weapon_broken", &CUIMainIngameWnd::m_ind_weapon_broken)
				.def_readonly("m_ind_helmet_broken", &CUIMainIngameWnd::m_ind_helmet_broken)
				.def_readonly("m_ind_outfit_broken", &CUIMainIngameWnd::m_ind_outfit_broken)
				.def_readonly("m_ind_overweight", &CUIMainIngameWnd::m_ind_overweight)
				.def_readonly("m_ind_boost_psy", &CUIMainIngameWnd::m_ind_boost_psy)
				.def_readonly("m_ind_boost_radia", &CUIMainIngameWnd::m_ind_boost_radia)
				.def_readonly("m_ind_boost_chem", &CUIMainIngameWnd::m_ind_boost_chem)
				.def_readonly("m_ind_boost_wound", &CUIMainIngameWnd::m_ind_boost_wound)
				.def_readonly("m_ind_boost_weight", &CUIMainIngameWnd::m_ind_boost_weight)
				.def_readonly("m_ind_boost_health", &CUIMainIngameWnd::m_ind_boost_health)
				.def_readonly("m_ind_boost_power", &CUIMainIngameWnd::m_ind_boost_power)
				.def_readonly("m_ind_boost_rad", &CUIMainIngameWnd::m_ind_boost_rad),

				class_< CUIZoneMap >("CUIZoneMap")
				.def(constructor<>())
				.def_readwrite("disabled", &CUIZoneMap::disabled)
				.def_readonly("visible", &CUIZoneMap::visible)
				.def("MapFrame", &CUIZoneMap::MapFrame)
				.def("Background", &CUIZoneMap::Background),

				class_< CUIMotionIcon, CUIWindow>("CUIMotionIcon")
				.def(constructor<>()),

				class_< CUIHudStatesWnd, CUIWindow>("CUIHudStatesWnd")
				.def(constructor<>())
				.def_readonly("m_back", &CUIHudStatesWnd::m_back)
				.def_readonly("m_ui_weapon_ammo_color_active", &CUIHudStatesWnd::m_ui_weapon_ammo_color_active)
				.def_readonly("m_ui_weapon_ammo_color_inactive", &CUIHudStatesWnd::m_ui_weapon_ammo_color_inactive)
				.def_readonly("m_ui_weapon_cur_ammo", &CUIHudStatesWnd::m_ui_weapon_cur_ammo)
				.def_readonly("m_ui_weapon_fmj_ammo", &CUIHudStatesWnd::m_ui_weapon_fmj_ammo)
				.def_readonly("m_ui_weapon_ap_ammo", &CUIHudStatesWnd::m_ui_weapon_ap_ammo)
				.def_readonly("m_ui_weapon_third_ammo", &CUIHudStatesWnd::m_ui_weapon_third_ammo)
				.def_readonly("m_fire_mode", &CUIHudStatesWnd::m_fire_mode)
				.def_readonly("m_ui_grenade", &CUIHudStatesWnd::m_ui_grenade)
				.def_readonly("m_ui_weapon_icon", &CUIHudStatesWnd::m_ui_weapon_icon)
				.def_readonly("m_ui_health_bar", &CUIHudStatesWnd::m_ui_health_bar)
				.def_readonly("m_ui_stamina_bar", &CUIHudStatesWnd::m_ui_stamina_bar)
				.def_readonly("m_radia_damage", &CUIHudStatesWnd::m_radia_damage)
				
	];
	module(L, "ActorMenu")
	[
		def("get_pda_menu", &GetPDAMenu),
		def("get_actor_menu", &GetActorMenu),
		def("get_menu_mode", &GrabMenuMode),
		def("get_maingame",&GetMainGameMenu)
	];
}

// ---- COOP: bunkB2u (the upgrades of the items of a client: the host decides, the clients show) ----
extern xrCriticalSection ui_lock; // HUDManager.cpp: the UI is drawn / updated under it; the Lua handlers below run on the net thread
extern bool coop_item_upgrade_data(CInventoryItem& item, const shared_str& upgrade_id); // inventory_item_upgrade.cpp

// HOST (level.coop_upgrade_install): the "yes" of the upgrade window for the item of a CLIENT. The Lua that calls it runs with db.actor = that client and has set the mechanic of Kord's module
// inventory_upgrades (can_upgrade_item: the price profile, the rank restrictors of Hermann), so his checks and his payment work for the right player. The request of a client is not trusted:
// the upgrade must belong to the item.
bool coop_upgrade_install(u16 item_id, LPCSTR upgrade_id)
{
	if (IsGameTypeSingle() || !OnServer() || !g_pGameLevel || !upgrade_id || !*upgrade_id)
		return false;
	inventory::upgrade::Manager* mgr = Level().m_upgrade_manager;
	if (!mgr)
		return false;
	CObject* o = Level().Objects.net_Find(item_id);
	PIItem item = o ? smart_cast<PIItem>(o) : nullptr;
	if (!item)
		return false;
	const shared_str id(upgrade_id);
	inventory::upgrade::Root* root = mgr->get_root(item->m_section_id);
	if (!mgr->get_upgrade(id) || !root || !root->contain_upgrade(id))
		return false;
	if (!mgr->upgrade_install(*item, id, false))
		return false;
	// the same as the "yes" of the window (CUIInventoryUpgradeWnd::OnMesBoxYes)
	luabind::functor<void> funct;
	ai().script_engine().functor("inventory_upgrades.effect_upgrade_item", funct);
	if (funct)
	{
		CGameObject* GO = item->cast_game_object();
		funct(GO->lua_game_object(), upgrade_id);
	}
	return true;
}

// HOST (level.coop_upgrade_list): the installed upgrades of the item as "id,id,id" (the order of the installation)
LPCSTR coop_upgrade_list(u16 item_id)
{
	static xr_string s;
	s.clear();
	if (!g_pGameLevel)
		return s.c_str();
	CObject* o = Level().Objects.net_Find(item_id);
	PIItem item = o ? smart_cast<PIItem>(o) : nullptr;
	if (!item)
		return s.c_str();
	for (const shared_str& it : item->get_upgrades())
	{
		if (!s.empty())
			s += ",";
		s += it.c_str();
	}
	return s.c_str();
}

// CLIENT (level.coop_upgrade_apply): the host says which upgrades the item has; they are put on the copy of the item here (data only) and the open upgrade window shows them at once
void coop_upgrade_apply(u16 item_id, LPCSTR list)
{
	if (IsGameTypeSingle() || OnServer() || !g_pGameLevel || !list)
		return;
	if (!Level().CoopUpgradeManager())
		return;
	CObject* o = Level().Objects.net_Find(item_id);
	PIItem item = o ? smart_cast<PIItem>(o) : nullptr;
	if (!item)
		return;
	xrCriticalSectionGuard coop_ui_guard(&ui_lock); // the net thread changes what the UI thread reads and draws
	bool changed = false;
	string256 id = {};
	const int n = _GetItemCount(list);
	for (int i = 0; i < n; ++i)
	{
		_GetItem(list, i, id, sizeof(id));
		if (id[0] && coop_item_upgrade_data(*item, shared_str(id)))
			changed = true;
	}
	if (!changed)
		return;
	CUIGameCustom* ui = CurrentGameUI();
	if (ui)
		ui->ActorMenu().CoopUpgradesChanged(item);
}

void CUIActorMenu::CoopUpgradesChanged(PIItem item)
{
	if (!IsShown() || m_currMenuMode != mmUpgrade || !m_pUpgradeWnd || m_pUpgradeWnd->get_inventory() != item)
		return;
	m_pUpgradeWnd->UpdateAllUpgrades();
	UpdateActor();
	if (m_upgrade_selected)
		SeparateUpgradeItem(); // as the solo "yes": an upgraded item does not stay in a stack of the plain ones
}
