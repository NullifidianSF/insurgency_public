#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <entitylump>

public Plugin myinfo = {
	name = "ins_skylife Linux Crash Fix",
	author = "Codex",
	description = "Prevents stale CP10 Insurgent spawn references during Linux preround by detaching the spawn points from the boat before entities spawn.",
	version = "1.0.1"
};

public void OnMapInit(const char[] mapName) {
	if (!StrEqual(mapName, "ins_skylife", false))
		return;

	char classname[64], parent[64];
	int detached;
	for (int i = 0; i < EntityLump.Length(); i++) {
		EntityLumpEntry entry = EntityLump.Get(i);
		if (entry.GetNextKey("classname", classname, sizeof(classname)) != -1
			&& StrEqual(classname, "ins_spawnpoint")) {
			int parentKey = entry.GetNextKey("parentname", parent, sizeof(parent));
			if (parentKey != -1 && StrEqual(parent, "boatcache", false)) {
				// Round cleanup removes boatcache and its attached children.
				entry.Erase(parentKey);
				detached++;
			}
		}
		delete entry;
	}

	PrintToServer("[ins_skylife_linux_crash_fix] Detached %d spawn points from boatcache.", detached);
}
