#include "StdAfx.h"


#include "Actor.h"
#include "../xrEngine/CameraBase.h"

#include "ActorEffector.h"
#include "holder_custom.h"
#ifdef DEBUG
#include "PHDebug.h"
#endif
#include "alife_space.h"
#include "Hit.h"
#include "PHDestroyable.h"
#include "Car.h"
#include "../Include/xrRender/Kinematics.h"
//#include "PHShellSplitter.h"

#include "actor_anim_defs.h"
#include "game_object_space.h"
#include "CharacterPhysicsSupport.h"
#include "Inventory.h"

#include "pch_script.h"
#include "game_object_space.h"
#include "script_game_object.h"
#include "../xrScripts/script_callback_ex.h"

// COOP (carfix26/29): pose of the front passenger = this clip on the whole body, then the legs of the steering pose on top (the legs part is overridden).
//  Picked in game from the actor clips. If the clip is not found, the normal steering pose is used. Another candidate that looked fine: animpoint_sit_high_idle_1.
static const char* const g_coop_pass_clip = "animpoint_sit_high_drink_in_2";

void CActor::attach_Vehicle(CHolderCustom* vehicle)
{
	if (vehicle == nullptr)
	{
		return;
	}

	if (m_holder)
	{
		return;
	}

	if (!IsGameTypeSingle() && !g_Alive()) // COOP (carfix30): a dead player is never seated again (stale car packet)
		return;

	if (!IsGameTypeSingle() && m_coop_down) // COOP: down2 -- nor a knocked down one
		return;

	CCar* car = vehicle->cast_car();
	if (car == nullptr)
	{
		return;
	}

	m_holder = vehicle;

	IRenderVisual* pVis = Visual();

	IKinematicsAnimated* V = pVis->dcast_PKinematicsAnimated();
	R_ASSERT(V);

	IKinematics* pK = PKinematics(pVis);

	// COOP: CCar::Enter() decided the seat (0 = driver, 1 = front passenger); single player is always the driver
	m_coop_seat = IsGameTypeSingle() ? 0 : car->CoopTakeEnterSeat();
	if (m_coop_seat != 0 ? !car->CoopAttachPassenger(this, m_coop_seat) : !m_holder->attach_Actor(this))
	{
		m_holder = nullptr;
		m_coop_seat = 0;
		return;
	}

	// temp play animation
	u16 anim_type = car->DriverAnimationType();
	SVehicleAnimCollection& anims = m_vehicle_anims->m_vehicles_type_collections[anim_type];
	{ // COOP (carfix26): the front passenger does not steer: a sitting clip for the whole body, the legs from the steering pose (clip order matters)
		MotionID coop_pose;
		coop_pose.invalidate();
		if (m_coop_seat != 0 && g_coop_pass_clip[0])
			coop_pose = V->ID_Cycle_Safe(g_coop_pass_clip);
		if (coop_pose.valid())
			V->PlayCycle(coop_pose, FALSE);
		else
			V->PlayCycle(anims.idles[0], FALSE);
		V->PlayCycle(anims.idles[1], FALSE);
	}

	ResetCallbacks();
	u16 head_bone = pK->LL_BoneID("bip01_head");
	pK->LL_GetBoneInstance(u16(head_bone)).set_callback(bctPhysics, VehicleHeadCallback, this);

	character_physics_support()->movement()->DestroyCharacter();
	mstate_wishful = 0;
	m_holderID = car->ID();

	SetWeaponHideState(INV_STATE_BLOCK_ALL, true);

	CStepManager::on_animation_start(MotionID(), 0);

	if (m_coop_seat != 0 && !IsGameTypeSingle() && this == Actor()) // COOP: tell the other machines that we sit on the passenger seat
	{
		NET_Packet coop_ev_sit;
		CGameObject::u_EventGen(coop_ev_sit, GEG_COOP_PASSENGER, car->ID());
		coop_ev_sit.w_u16(ID());
		coop_ev_sit.w_u8(1);
		coop_ev_sit.w_u8(m_coop_seat); // COOP (carfix33): which seat
		CGameObject::u_EventSend(coop_ev_sit);
	}
	this->callback(GameObject::eAttachVehicle)(car->lua_game_object());
}

// COOP (carfix30): a player who dies on a seat (driver or front passenger) is put outside on his side and unseated on EVERY machine
// (CActor::Die runs everywhere). Seated, the character does not exist (DestroyCharacter in attach_Vehicle), so only the transform is moved;
// CEntityAlive::Die -> in_Die then makes the ragdoll (it is skipped while Holder() is set). The loot stays on the body.
void CActor::coop_EjectDead()
{
	if (IsGameTypeSingle() || m_holder == nullptr)
		return;
	CCar* car = m_holder->cast_car();
	if (car == nullptr)
		return;

	const Fvector out_pos = car->CoopDeadExitPosition(this);
	if (m_coop_seat != 0)
		car->CoopDetachPassenger(m_coop_seat);
	else
		m_holder->detach_Actor(); // also resets the keys, the engine drive and hides the car panel of the local driver

	XFORM().c.set(out_pos);
	m_holder = nullptr;
	m_holderID = u16(-1);
	m_coop_seat = 0;
	SetCallbacks();
	SetWeaponHideState(INV_STATE_BLOCK_ALL, false);
	this->callback(GameObject::eDetachVehicle)(car->lua_game_object());
}

// COOP: down2 -- a knocked down player is thrown out of the car, about 2 m from his door (runs on EVERY machine)
void CActor::coop_EjectDowned()
{
	if (IsGameTypeSingle() || m_holder == nullptr)
		return;
	CCar* car = m_holder->cast_car();
	if (car == nullptr)
		return;

	const Fvector out_pos = car->CoopExitPoint(this, 3.1f); // the door is about 1.1 m from the middle of the car
	car->PPhysicsShell()->SplitterHolderDeactivate();
	character_physics_support()->movement()->SetPosition(out_pos);
	if (!character_physics_support()->movement()->ActivateBoxDynamic(0))
	{
		character_physics_support()->movement()->CreateCharacter();
		character_physics_support()->movement()->ActivateBox(0);
		character_physics_support()->movement()->SetPosition(out_pos);
	}
	car->PPhysicsShell()->SplitterHolderActivate();

	if (m_coop_seat != 0)
		car->CoopDetachPassenger(m_coop_seat);
	else
		m_holder->detach_Actor();

	XFORM().c.set(out_pos);
	character_physics_support()->movement()->SetVelocity(Fvector().set(0.f, 0.f, 0.f));
	m_holder = nullptr;
	m_holderID = u16(-1);
	m_coop_seat = 0;
	SetCallbacks();
	IKinematicsAnimated* V = Visual()->dcast_PKinematicsAnimated();
	V->PlayCycle(m_anims->m_normal.legs_idle);
	V->PlayCycle(m_anims->m_normal.m_torso_idle);
	SetWeaponHideState(INV_STATE_BLOCK_ALL, false);
	this->callback(GameObject::eDetachVehicle)(car->lua_game_object());
}

void CActor::detach_Vehicle()
{
	if (m_holder == nullptr)
	{
		return;
	}

	CCar* car = m_holder->cast_car();
	if (car == nullptr)
	{
		return;
	}

	car->PPhysicsShell()->SplitterHolderDeactivate();
	// COP_ENGINE_PATCH: COP-ENG-202 - test the walking capsule at the exit,
	// not inside the occupied seat where contact resolution launches it.
	Fvector previous_position = Position();
	character_physics_support()->movement()->GetPosition(previous_position);
	const bool safe_exit = car->UsesSafeVehicleExit();
	const Fvector exit_velocity = m_holder->ExitVelocity();
	// COOP (carfix33): a REMOTE player (seen by another machine) must always leave the seat: his exact position arrives with his next
	// update, but if the capsule test here fails (e.g. a closed or blocked door next to the seat) he stayed seated for the observer and his
	// movements were not applied. So: test the capsule OUTSIDE the car on his side, and if it still fails, create the character anyway.
	const bool coop_remote = !IsGameTypeSingle() && this != Actor(); // COOP (carfix37): also for the safe-exit (DCP) cars
	Fvector coop_exit_pos = previous_position;
	if (coop_remote)
	{
		coop_exit_pos = car->CoopDeadExitPosition(this);
		character_physics_support()->movement()->SetPosition(coop_exit_pos);
	}
	if (safe_exit && !coop_remote)
		character_physics_support()->movement()->SetPosition(m_holder->ExitPosition());

	if (!character_physics_support()->movement()->ActivateBoxDynamic(0))
	{
		if (!coop_remote)
		{
			if (safe_exit)
				character_physics_support()->movement()->SetPosition(previous_position);
			car->PPhysicsShell()->SplitterHolderActivate();
			return;
		}
		character_physics_support()->movement()->CreateCharacter();
		character_physics_support()->movement()->ActivateBox(0);
		character_physics_support()->movement()->SetPosition(coop_exit_pos);
	}

	car->PPhysicsShell()->SplitterHolderActivate();
	if (m_coop_seat != 0 && !IsGameTypeSingle() && this == Actor()) // COOP: tell the other machines that we left the passenger seat
	{
		NET_Packet coop_ev_leave;
		CGameObject::u_EventGen(coop_ev_leave, GEG_COOP_PASSENGER, car->ID());
		coop_ev_leave.w_u16(ID());
		coop_ev_leave.w_u8(0);
		CGameObject::u_EventSend(coop_ev_leave);
	}
	if (m_coop_seat != 0) // COOP: the passenger leaves; the driver (if any) stays
		car->CoopDetachPassenger(m_coop_seat);
	else
		m_holder->detach_Actor();

	// Preserve the solver's collision-checked position instead of teleporting
	// the capsule back into a panel after the clearance test succeeded.
	if (!safe_exit && !coop_remote)
		character_physics_support()->movement()->SetPosition(m_holder->ExitPosition());
	character_physics_support()->movement()->SetVelocity(exit_velocity);

	r_model_yaw = -m_holder->Camera()->yaw;
	r_torso.yaw = r_model_yaw;
	r_model_yaw_dest = r_model_yaw;
	m_holder = nullptr;
	SetCallbacks();

	IKinematicsAnimated* V = Visual()->dcast_PKinematicsAnimated();
	R_ASSERT(V);

	V->PlayCycle(m_anims->m_normal.legs_idle);
	V->PlayCycle(m_anims->m_normal.m_torso_idle);
	m_holderID = u16(-1);
	m_coop_seat = 0; // COOP: left the vehicle

	SetWeaponHideState(INV_STATE_BLOCK_ALL, false);
	this->callback(GameObject::eDetachVehicle)(car->lua_game_object());
}

bool CActor::use_Vehicle(CHolderCustom* object)
{
	CHolderCustom* vehicle = object;
	Fvector center;
	Center(center);
	if (m_holder)
	{
		if (!vehicle && m_holder->Use(Device.vCameraPosition, Device.vCameraDirection, center))
		{
			detach_Vehicle();
		}
		else
		{
			if (m_holder == vehicle)
			{
				if (m_holder->Use(Device.vCameraPosition, Device.vCameraDirection, center))
				{
					detach_Vehicle();
				}
			}
		}
		return true;
	}
	else
	{
		if (vehicle != nullptr)
		{
			if (vehicle->Use(Device.vCameraPosition, Device.vCameraDirection, center))
			{
				if (pCamBobbing)
				{
					Cameras().RemoveCamEffector(eCEBobbing);
					pCamBobbing = nullptr;
				}

				attach_Vehicle(vehicle);
			}
			else if (CCar* car = vehicle->cast_car())
			{
				this->callback(GameObject::eUseVehicle)(car->lua_game_object());
			}

			return true;
		}
		return false;
	}
}

void CActor::on_requested_spawn(CObject* object)
{
	CCar* car = object != nullptr ? object->cast_car() : nullptr;
	attach_Vehicle(car);
}
