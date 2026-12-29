////////////////////////////////////////////////////////////////////////////
//	Module 		: alife_object_registry.cpp
//	Created 	: 15.01.2003
//  Modified 	: 12.05.2004
//	Author		: Dmitriy Iassenev
//	Description : ALife object registry
////////////////////////////////////////////////////////////////////////////

#include "StdAfx.h"
#include "alife_object_registry.h"
#include "ai_debug.h"
#include "Level.h" // COOP: worldfix1
#include "xrServer.h" // COOP: worldfix1

// COOP: worldfix1 -- how many children of the last save were NOT in the A-Life registry (see CALifeObjectRegistry::save)
static u32 s_coop_unreg_saved = 0;

CALifeObjectRegistry::CALifeObjectRegistry	(LPCSTR section)
{
}

CALifeObjectRegistry::~CALifeObjectRegistry	()
{
	OBJECT_REGISTRY::iterator const B	= m_objects.begin();
	OBJECT_REGISTRY::iterator I			= B;
	OBJECT_REGISTRY::iterator const E	= m_objects.end();
	for ( ; I != E; ++I)
		(*I).second->on_unregister	();

	for (I = B; I != E; ++I)
		xr_delete					((*I).second);

	m_objects_as_vec.clear();
}

bool CALifeObjectRegistry::save				(IWriter &memory_stream, CSE_ALifeDynamicObject *object, u32 &object_count)
{
	++object_count;

	// This function recurses through inventory parents; keep the larger packet off the stack.
	auto packet_storage = std::make_unique<NET_Packet>();
	NET_Packet& tNetPacket = *packet_storage;
	// Spawn
	object->Spawn_Write			(tNetPacket,TRUE);
	if (tNetPacket.write_failed()) { Msg("! [SAVE239] Spawn packet overflow id=%u section=%s", object->ID, object->s_name.c_str()); return false; }
	memory_stream.w_u16			(u16(tNetPacket.B.count));
	memory_stream.w				(tNetPacket.B.data,tNetPacket.B.count);

	// Update
	tNetPacket.w_begin			(M_UPDATE);
	object->UPDATE_Write		(tNetPacket);
	if (tNetPacket.write_failed()) { Msg("! [SAVE239] Update packet overflow id=%u section=%s", object->ID, object->s_name.c_str()); return false; }

	memory_stream.w_u16			(u16(tNetPacket.B.count));
	memory_stream.w				(tNetPacket.B.data,tNetPacket.B.count);

	ALife::OBJECT_VECTOR::const_iterator	I = object->children.begin();
	ALife::OBJECT_VECTOR::const_iterator	E = object->children.end();
	for ( ; I != E; ++I) {
		CSE_ALifeDynamicObject	*child = this->object(*I,true);
		// COOP: worldfix1 -- in coop an item put into a container by the coop code (spawn_begin/spawn_end: start kit, record apply, ...) is a server entity and a
		// CHILD of its parent, but it is not in the A-Life registry. objects().object(id) is then null and the item (and everything the safe / crate / car trunk
		// held) was silently left out of the save. The entity table of the server still has it: save it through its parent, the same way as a registered child.
		if (!child && !IsGameTypeSingle() && g_pGameLevel && Level().Server)
		{
			CSE_Abstract* coop_e = Level().Server->ID_to_entity(*I);
			child = (coop_e && coop_e->cast_inventory_item()) ? smart_cast<CSE_ALifeDynamicObject*>(coop_e) : nullptr; // items only: never a player body or a creature
			if (child && child->can_save())
			{
				++s_coop_unreg_saved;
			}
		}
		if (!child)
			continue;

		if (!child->can_save())
			continue;

		if (!save(memory_stream,child,object_count)) return false;
	}
	return true;
}

bool CALifeObjectRegistry::save				(IWriter &memory_stream)
{
	Msg							("* Saving objects...");
	s_coop_unreg_saved = 0; // COOP: worldfix1
	memory_stream.open_chunk	(OBJECT_CHUNK_DATA);

	u32							position = memory_stream.tell();
	memory_stream.w_u32			(u32(-1));

	u32							object_count = 0;
	OBJECT_REGISTRY::iterator	I = m_objects.begin();
	OBJECT_REGISTRY::iterator	E = m_objects.end();
	for ( ; I != E; ++I) {
		if (!(*I).second->can_save())
			continue;

		if ((*I).second->redundant())
			continue;

		if ((*I).second->ID_Parent != 0xffff)
			continue;

		if (!save(memory_stream,(*I).second, object_count)) return false;
	}
	
	u32							last_position = memory_stream.tell();
	memory_stream.seek			(position);
	memory_stream.w_u32			(object_count);
	memory_stream.seek			(last_position);

	memory_stream.close_chunk	();
	
	Msg							("* %d objects are successfully saved",object_count);
	if (s_coop_unreg_saved) // COOP: worldfix1
		Msg("* [coop-save239] %u of the saved objects were not in the A-Life registry (children of registered parents): saved through the server entity table", s_coop_unreg_saved);
	return true;
}

CSE_ALifeDynamicObject *CALifeObjectRegistry::get_object		(IReader &file_stream)
{
	NET_Packet				tNetPacket;
	u16						u_id;
	// Spawn
	tNetPacket.B.count		= file_stream.r_u16();
	file_stream.r			(tNetPacket.B.data,tNetPacket.B.count);
	tNetPacket.r_begin		(u_id);
	R_ASSERT2				(M_SPAWN==u_id,"Invalid packet ID (!= M_SPAWN)");

	string64				s_name;
	tNetPacket.r_stringZ	(s_name);
#ifdef DEBUG
	if (psAI_Flags.test(aiALife)) {
		Msg					("Loading object %s [%d]b", s_name, tNetPacket.B.count);
	}
#endif
	// create entity
	CSE_Abstract			*tpSE_Abstract = F_entity_Create	(s_name);
	R_ASSERT2				(tpSE_Abstract,"Can't create entity.");
	CSE_ALifeDynamicObject	*tpALifeDynamicObject = smart_cast<CSE_ALifeDynamicObject*>(tpSE_Abstract);
	R_ASSERT2				(tpALifeDynamicObject,"Non-ALife object in the saved game!");
	tpALifeDynamicObject->Spawn_Read(tNetPacket);

	// Update
	tNetPacket.B.count		= file_stream.r_u16();
	file_stream.r			(tNetPacket.B.data,tNetPacket.B.count);
	tNetPacket.r_begin		(u_id);
	R_ASSERT2				(M_UPDATE==u_id,"Invalid packet ID (!= M_UPDATE)");
	tpALifeDynamicObject->UPDATE_Read(tNetPacket);

	return					(tpALifeDynamicObject);
}

void CALifeObjectRegistry::load(IReader& file_stream)
{
	Msg("* Loading objects...");
	R_ASSERT2(file_stream.find_chunk(OBJECT_CHUNK_DATA), "Can't find chunk OBJECT_CHUNK_DATA!");

	// COP_ENGINE_PATCH: COP-ENG-339 - the save contains only native offline objects.
	m_pending_online = {};
	m_objects.clear();

	u32							count = file_stream.r_u32();
	CSE_ALifeDynamicObject** objects = (CSE_ALifeDynamicObject**)_alloca(count * sizeof(CSE_ALifeDynamicObject*));

	CSE_ALifeDynamicObject** I = objects;
	CSE_ALifeDynamicObject** E = objects + count;
	for (; I != E; ++I) {
		*I = get_object(file_stream);
		add(*I);
	}

	Msg("* %d objects are successfully loaded", count);
}
