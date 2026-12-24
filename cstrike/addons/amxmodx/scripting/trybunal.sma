/*
 * Trybunal - anty-cheat z "czarna skrzynka" i glosowaniem graczy na bana
 * Autor: AK-DeVLab
 *
 * Serwer zbiera dowody (celowanie, odrzut, skoki, predkosc, pliki czitow),
 * a gracze glosuja, widzac te dowody w menu. Im slabsze dowody, tym wiecej
 * glosow potrzeba. Kto rzuca falszywe oskarzenia, traci prawo do glosowan.
 *
 * Wymaga: AMX Mod X 1.9+, moduly: cstrike, fakemeta, hamsandwich, nvault
 * Opcjonalnie: ReChecker (wykrywanie plikow czitow), AmxBans
 * Licencja: GPL v2 lub nowsza
 */

#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>
#include <nvault>
#include <xs>

#define PLUGIN  "Trybunal"
#define VERSION "1.2"
#define AUTHOR  "AK-DeVLab"

#define MENU_VOTE   "TrybunalGlos"
#define TASK_TRACK  8100
#define TASK_DECAY  8200
#define TASK_VOTE   8300
#define FILE_PATH   34      // miejsce sciezki w danych zadania task_File
#define FILE_DATA   98
#define TASK_KICK   8400

// ---- Moduly wykrywania. Litera = wlacznik w cvarze trybunal_moduly ----
enum
{
	M_ANGLES,   // a - niemozliwy kat patrzenia (anti-aim)
	M_SILENT,   // b - silent aim: skok na przeciwnika i powrot w sasiedniej klatce
	M_SNAP,     // c - przeskok na cel i headshot w tej samej klatce
	M_TRIGGER,  // d - triggerbot
	M_RECOIL,   // e - brak odrzutu
	M_HS,       // f - odsetek headshotow
	M_BHOP,     // g - skrypt / hack na bhop
	M_CLICK,    // h - autoklikacz pistoletow
	M_SPIN,     // i - spinbot
	M_SPEED,    // j - speedhack
	M_WALL,     // k - sledzenie przeciwnika przez sciane
	M_FILE      // l - plik czita (zgloszony przez ReChecker)
};

#define MODULES 12

// punkty za jedno wykrycie i najwiecej, ile moze dac jeden modul
new const Float:g_Weight[MODULES] = { 50.0, 25.0, 8.0, 30.0, 25.0, 25.0, 20.0, 15.0, 25.0, 25.0, 10.0, 100.0 };
new const Float:g_Cap[MODULES]    = { 100.0, 100.0, 40.0, 70.0, 75.0, 40.0, 40.0, 30.0, 60.0, 60.0, 30.0, 100.0 };
new const g_ModKey[MODULES][] = {
	"TRY_M_ANGLES", "TRY_M_SILENT", "TRY_M_SNAP", "TRY_M_TRIGGER", "TRY_M_RECOIL", "TRY_M_HS",
	"TRY_M_BHOP", "TRY_M_CLICK", "TRY_M_SPIN", "TRY_M_SPEED", "TRY_M_WALL", "TRY_M_FILE"
};

#define LEVEL_ALERT  60.0   // adminowie dostaja powiadomienie
#define LEVEL_STRONG 100.0  // mocne dowody
#define DECAY        0.9885 // co 10 s; polowa punktow znika po 10 minutach

#define MAX_MSEC     20     // przy mniej niz 50 FPS nie oceniamy pojedynczych klatek
#define TRIG_SAMPLES 15
#define TRIG_BAD     9
#define BHOP_STREAK  12
#define CLICK_NUM    15
#define HS_MIN_KILLS 20

#define GUNS    ((1<<CSW_P228)|(1<<CSW_SCOUT)|(1<<CSW_XM1014)|(1<<CSW_MAC10)|(1<<CSW_AUG)|(1<<CSW_ELITE)|(1<<CSW_FIVESEVEN)|(1<<CSW_UMP45)|(1<<CSW_SG550)|(1<<CSW_GALIL)|(1<<CSW_FAMAS)|(1<<CSW_USP)|(1<<CSW_GLOCK18)|(1<<CSW_AWP)|(1<<CSW_MP5NAVY)|(1<<CSW_M249)|(1<<CSW_M3)|(1<<CSW_M4A1)|(1<<CSW_TMP)|(1<<CSW_G3SG1)|(1<<CSW_DEAGLE)|(1<<CSW_SG552)|(1<<CSW_AK47)|(1<<CSW_P90))
#define PISTOLS ((1<<CSW_P228)|(1<<CSW_ELITE)|(1<<CSW_FIVESEVEN)|(1<<CSW_USP)|(1<<CSW_GLOCK18)|(1<<CSW_DEAGLE))
#define AUTOS   ((1<<CSW_MAC10)|(1<<CSW_AUG)|(1<<CSW_UMP45)|(1<<CSW_GALIL)|(1<<CSW_FAMAS)|(1<<CSW_MP5NAVY)|(1<<CSW_M249)|(1<<CSW_M4A1)|(1<<CSW_TMP)|(1<<CSW_SG552)|(1<<CSW_AK47)|(1<<CSW_P90))

// ---- Czarna skrzynka ----
new Float:g_Pts[33][MODULES];
new g_Hits[33][MODULES];
new g_Fact[33][MODULES][48];
new g_Level[33], g_Case[33];
new Trie:g_Saved;           // punkty graczy, ktorzy wyszli (do konca mapy)

new bool:g_Watch[33];
new g_Clock[33];            // zegar klienta w ms (suma msec)
new g_Hist[33];             // ile kolejnych klatek mamy w historii katow
new Float:g_A0[33][3], Float:g_A1[33][3], Float:g_A2[33][3];
new Float:g_Delta[33];
new g_OldBtn[33];
new bool:g_AtkPrev[33], bool:g_FreshNow[33], bool:g_SnapWait[33];
new g_BadPitch[33];

new bool:g_Aimed[33], bool:g_AimTaken[33];
new g_AimEnter[33], g_AimLast[33];
new g_TrigNum[33], g_TrigFast[33], g_TrigSum[33];

new g_SprayShots[33];
new Float:g_LastPunch[33], Float:g_VMin[33], Float:g_VMax[33], Float:g_PMin[33], Float:g_PMax[33];

new bool:g_OldGround[33], g_GroundCmds[33], g_Bhop[33];
new g_ClickLast[33], g_ClickNum[33], g_ClickDt[33][CLICK_NUM];
new Float:g_YawSum[33], g_YawStart[33], g_SpinSecs[33];
new Float:g_SpdReal[33], g_SpdSys[33], g_SpdClock[33], g_SpdBad[33];
new g_Kills[33], g_HS[33], g_AllKills[33], g_AllHS[33];
new g_TrackWho[33], g_TrackTicks[33];
new Float:g_TrackYaw[33], Float:g_TrackTurn[33];
new Float:g_Joined[33];

// ---- Glosowanie ----
new bool:g_VoteOn, g_VoteTarget, g_VoteStarter, g_VoteReason, g_VoteLeft, g_VoteRatio, g_VoteNeed;
new g_VoteYes, g_VoteNo, g_VoteAll;
new bool:g_Voter[33], bool:g_Voted[33];
new g_VoteKey[36], g_VoteStarterKey[36], g_VoteName[32];
new Float:g_NextVote, Float:g_PlayerNext[33];
new Trie:g_Cleared;         // uniewinnieni: klucz -> czas, do ktorego nie mozna ich oskarzyc
new g_PickReason[33];
new g_Sync;

new const g_ReasonKey[][] = { "TRY_R_CHEATS", "TRY_R_INSULTS", "TRY_R_GRIEF" };

new g_Vault, g_MaxPlayers, g_Trace;
new cvModules, cvAdminFlag, cvAutoBan, cvAutoBanTime, cvBanCmd, cvFileAction, cvFileBanTime;
new cvVote, cvVoteTime, cvVoteRatio, cvVoteQuorum, cvVoteMinYes, cvVoteMinPlayers, cvVoteMinStay, cvVoteDelay, cvBanTime, cvFalseMax, cvBots;
new g_ModFlags = -1;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	register_dictionary("trybunal.txt");

	register_cvar("trybunal_version", VERSION, FCVAR_SERVER | FCVAR_SPONLY);
	cvModules        = register_cvar("trybunal_moduly", "abcdefghijkl");
	cvAdminFlag      = register_cvar("trybunal_admin_flaga", "d");
	cvAutoBan        = register_cvar("trybunal_autoban", "0");
	cvAutoBanTime    = register_cvar("trybunal_autoban_czas", "1440");
	cvBanCmd         = register_cvar("trybunal_ban_cmd", "amx_ban '#%userid%' '%minutes%' '%reason%'");
	cvFileAction     = register_cvar("trybunal_plik_kara", "1");
	cvFileBanTime    = register_cvar("trybunal_plik_czas", "1440");
	cvVote           = register_cvar("trybunal_glosowanie", "1");
	cvVoteTime       = register_cvar("trybunal_glos_czas", "25");
	cvVoteRatio      = register_cvar("trybunal_glos_procent", "70");
	cvVoteQuorum     = register_cvar("trybunal_glos_kworum", "40");
	cvVoteMinYes     = register_cvar("trybunal_glos_min_za", "4");
	cvVoteMinPlayers = register_cvar("trybunal_glos_min_graczy", "6");
	cvVoteMinStay    = register_cvar("trybunal_glos_min_minut", "3");
	cvVoteDelay      = register_cvar("trybunal_glos_przerwa", "180");
	cvBanTime        = register_cvar("trybunal_glos_ban", "60");
	cvFalseMax       = register_cvar("trybunal_falszywe_max", "3");
	cvBots           = register_cvar("trybunal_boty", "0"); // tylko do testow

	register_forward(FM_CmdStart, "fw_CmdStart");
	RegisterHam(Ham_Spawn, "player", "fw_Spawn", 1);
	register_event("DeathMsg", "ev_Death", "a");

	register_clcmd("say", "cmd_Say");
	register_clcmd("say_team", "cmd_Say");
	register_concmd("amx_trybunal", "cmd_Report", ADMIN_KICK, "[gracz] - dowody anty-cheatu");
	register_concmd("amx_trybunal_anuluj", "cmd_Cancel", ADMIN_KICK, "- przerywa glosowanie");
	register_concmd("amx_trybunal_czysc", "cmd_Clear", ADMIN_BAN, "<gracz> - kasuje punkty gracza");
	register_srvcmd("trybunal_plik", "cmd_File");

	register_menucmd(register_menuid(MENU_VOTE), MENU_KEY_8 | MENU_KEY_9, "menu_Vote");

	g_MaxPlayers = get_maxplayers();
	g_Sync = CreateHudSyncObj();
	g_Saved = TrieCreate();
	g_Cleared = TrieCreate();
	g_Trace = create_tr2();
	g_Vault = nvault_open("trybunal");
	if (g_Vault != INVALID_HANDLE) nvault_prune(g_Vault, 0, get_systime() - 90 * 86400);

	set_task(0.1, "task_Track", TASK_TRACK, _, _, "b");
	set_task(10.0, "task_Decay", TASK_DECAY, _, _, "b");
}

public plugin_cfg() set_task(1.0, "read_config");
public read_config()
{
	new f[32];
	get_pcvar_string(cvModules, f, charsmax(f));
	g_ModFlags = read_flags(f);
}

public plugin_end()
{
	TrieDestroy(g_Saved);
	TrieDestroy(g_Cleared);
	free_tr2(g_Trace);
	if (g_Vault != INVALID_HANDLE) nvault_close(g_Vault);
}

/* ---------------- Gracze ---------------- */

public client_putinserver(id)
{
	for (new m = 0; m < MODULES; m++)
	{
		g_Pts[id][m] = 0.0;
		g_Hits[id][m] = 0;
		g_Fact[id][m][0] = 0;
	}
	g_Level[id] = 0;
	g_Case[id] = 0;
	g_Clock[id] = 0;
	g_SpdReal[id] = 0.0;
	g_SpdBad[id] = 0;
	g_Kills[id] = g_HS[id] = g_AllKills[id] = g_AllHS[id] = 0;
	g_TrigNum[id] = g_TrigFast[id] = g_TrigSum[id] = 0;
	g_ClickNum[id] = 0;
	g_ClickLast[id] = 0;
	g_Joined[id] = get_gametime();
	g_PlayerNext[id] = 0.0;
	g_Voter[id] = false;
	g_Voted[id] = false;
	reset_motion(id);

	g_Watch[id] = !is_user_hltv(id) && (!is_user_bot(id) || get_pcvar_num(cvBots));
	if (!g_Watch[id]) return;

	new key[36];
	player_key(id, key, charsmax(key));
	TrieGetArray(g_Saved, key, g_Pts[id], MODULES);
	g_Level[id] = level_of(total(id));

	// wyrok zapadl, gdy gracz uciekl w trakcie glosowania
	new vk[48], end;
	formatex(vk, charsmax(vk), "ban_%s", key);
	end = vault_num(vk);
	if (end > get_systime())
		server_cmd("kick #%d ^"%L^"", get_user_userid(id), id, "TRY_KICK_LEFT", (end - get_systime()) / 60 + 1);
}

public client_disconnected(id)
{
	g_Pts[id][M_FILE] = 0.0;    // plik sprawdzimy ponownie przy nastepnym wejsciu
	if (g_Watch[id] && total(id) > 1.0)
	{
		new key[36];
		player_key(id, key, charsmax(key));
		TrieSetArray(g_Saved, key, g_Pts[id], MODULES);
	}
	g_Watch[id] = false;
	remove_task(id + TASK_KICK);

	if (!g_VoteOn) return;
	if (id == g_VoteTarget) g_VoteTarget = 0;      // glosowanie trwa dalej, wyrok zapisze sie na pozniej
	if (g_Voter[id])
	{
		g_Voter[id] = false;
		if (!g_Voted[id]) g_VoteAll--;
	}
	if (id == g_VoteStarter) g_VoteStarter = 0;
}

reset_motion(id)
{
	g_Hist[id] = 0;
	g_AtkPrev[id] = false;
	g_SnapWait[id] = false;
	g_BadPitch[id] = 0;
	g_Aimed[id] = false;
	g_AimLast[id] = -1000;
	g_SprayShots[id] = 0;
	g_LastPunch[id] = 0.0;
	g_Bhop[id] = 0;
	g_GroundCmds[id] = 9;
	g_OldGround[id] = true;
	g_YawSum[id] = 0.0;
	g_YawStart[id] = g_Clock[id];
	g_SpinSecs[id] = 0;
	g_TrackWho[id] = 0;
}

public fw_Spawn(id) if (is_user_alive(id)) reset_motion(id);

player_key(id, key[], len)
{
	get_user_authid(id, key, len);
	// bez wlasnego SteamID rozpoznajemy po IP
	if (is_user_bot(id)) get_user_name(id, key, len);
	else if ((!equal(key, "STEAM_", 6) && !equal(key, "VALVE_", 6)) || contain(key, "_ID_") != -1) get_user_ip(id, key, len, 1);
}

vault_num(const key[]) return g_Vault == INVALID_HANDLE ? 0 : nvault_get(g_Vault, key);

vault_set(const key[], value)
{
	if (g_Vault == INVALID_HANDLE) return;
	new v[16];
	num_to_str(value, v, charsmax(v));
	nvault_set(g_Vault, key, v);
}

/* ---------------- Analiza ruchow ---------------- */

Float:wrap(Float:a)
{
	while (a > 180.0) a -= 360.0;
	while (a < -180.0) a += 360.0;
	return a;
}

Float:ang_dist(const Float:a[3], const Float:b[3])
{
	new Float:p = wrap(a[0] - b[0]);
	new Float:y = wrap(a[1] - b[1]) * floatcos(a[0], degrees);
	return floatsqroot(p * p + y * y);
}

public fw_CmdStart(id, uc, seed)
{
	if (!g_Watch[id]) return FMRES_IGNORED;

	new msec = get_uc(uc, UC_Msec);
	g_Clock[id] += msec;
	check_speed(id);

	if (!is_user_alive(id)) { g_OldBtn[id] = 0; return FMRES_IGNORED; }

	static Float:ang[3], Float:punch[3];
	get_uc(uc, UC_ViewAngles, ang);
	ang[0] = wrap(ang[0]);    // kat z sieci moze przyjsc jako 271 zamiast -89
	new btn = get_uc(uc, UC_Buttons);

	// serwer sam obrocil gracza (respawn, teleport) - zaczynamy historie od nowa
	// (u botow ta flaga nigdy nie gasnie, bo nie maja klienta)
	if (pev(id, pev_fixangle) && !is_user_bot(id)) { reset_motion(id); g_OldBtn[id] = btn; return FMRES_IGNORED; }

	xs_vec_copy(g_A1[id], g_A2[id]);
	xs_vec_copy(g_A0[id], g_A1[id]);
	xs_vec_copy(ang, g_A0[id]);
	if (g_Hist[id] < 1000) g_Hist[id]++;
	g_Delta[id] = g_Hist[id] > 1 ? ang_dist(ang, g_A1[id]) : 0.0;

	new weapon = get_user_weapon(id);
	new bool:gun = bool:(GUNS & (1 << weapon));
	new bool:attack = bool:(btn & IN_ATTACK);
	new bool:fresh = attack && !(g_OldBtn[id] & IN_ATTACK);
	new bool:smooth = msec <= MAX_MSEC;
	new fact[48];
	pev(id, pev_punchangle, punch);

	// --- niemozliwy kat: gra nie pozwala patrzec wyzej ani nizej niz 89 stopni
	if (floatabs(ang[0]) > 90.0)
	{
		if (++g_BadPitch[id] == 3)
		{
			formatex(fact, charsmax(fact), "%.0f st.", ang[0]);
			report(id, M_ANGLES, fact);
		}
	}

	// --- silent aim: celownik skacze na jedna klatke strzalu i wraca dokladnie tam, gdzie byl
	if (smooth && g_AtkPrev[id] && g_Aimed[id] && g_Hist[id] > 30)
	{
		new Float:jump = ang_dist(g_A1[id], g_A2[id]);
		if (jump >= 10.0 && ang_dist(ang, g_A2[id]) <= 1.0)
		{
			formatex(fact, charsmax(fact), "%.0f st.", jump);
			report(id, M_SILENT, fact);
		}
	}

	// --- przeskok i headshot: po trafieniu celownik stoi jak wryty
	if (g_SnapWait[id])
	{
		g_SnapWait[id] = false;
		if (smooth && g_Delta[id] <= 0.3)
		{
			formatex(fact, charsmax(fact), "%.0f st.", ang_dist(g_A1[id], g_A2[id]));
			report(id, M_SNAP, fact);
		}
	}
	g_FreshNow[id] = fresh && gun && smooth;
	g_AtkPrev[id] = attack && gun;

	if (gun && smooth) check_trigger(id, ang, punch, fresh);
	check_recoil(id, ang, punch, attack && (AUTOS & (1 << weapon)) != 0);
	if (fresh && (PISTOLS & (1 << weapon))) check_clicks(id);
	check_bhop(id, btn, smooth);
	check_spin(id);

	g_OldBtn[id] = btn;
	return FMRES_IGNORED;
}

// Czas od wejscia przeciwnika w celownik do nacisniecia strzalu.
// Czlowiek potrzebuje 150-250 ms, triggerbot strzela w tej samej klatce.
check_trigger(id, const Float:ang[3], const Float:punch[3], bool:fresh)
{
	new bool:aimed = aims_enemy(id, ang, punch);
	if (aimed)
	{
		if (!g_Aimed[id] && g_Clock[id] - g_AimLast[id] > 150)
		{
			g_AimEnter[id] = g_Clock[id];
			g_AimTaken[id] = false;
		}
		g_AimLast[id] = g_Clock[id];
	}
	g_Aimed[id] = aimed;
	if (!fresh || !aimed || g_AimTaken[id]) return;

	g_AimTaken[id] = true;
	new dwell = g_Clock[id] - g_AimEnter[id];
	g_TrigNum[id]++;
	g_TrigSum[id] += min(dwell, 1000);
	if (dwell <= 12) g_TrigFast[id]++;
	if (g_TrigNum[id] < TRIG_SAMPLES) return;

	if (g_TrigFast[id] >= TRIG_BAD)
	{
		new fact[48];
		formatex(fact, charsmax(fact), "%d/%d <12 ms", g_TrigFast[id], g_TrigNum[id]);
		report(id, M_TRIGGER, fact);
	}
	g_TrigNum[id] = g_TrigFast[id] = g_TrigSum[id] = 0;
}

bool:aims_enemy(id, const Float:ang[3], const Float:punch[3])
{
	static Float:src[3], Float:ofs[3], Float:dir[3], Float:end[3];
	pev(id, pev_origin, src);
	pev(id, pev_view_ofs, ofs);
	xs_vec_add(src, ofs, src);
	xs_vec_add(ang, punch, dir);
	angle_vector(dir, ANGLEVECTOR_FORWARD, dir);
	xs_vec_mul_scalar(dir, 4096.0, dir);
	xs_vec_add(src, dir, end);
	engfunc(EngFunc_TraceLine, src, end, DONT_IGNORE_MONSTERS, id, g_Trace);
	new hit = get_tr2(g_Trace, TR_pHit);
	return is_enemy(id, hit);
}

bool:is_enemy(id, p)
{
	if (p < 1 || p > g_MaxPlayers || p == id || !is_user_alive(p)) return false;
	return cs_get_user_team(p) != cs_get_user_team(id);
}

// W serii odrzut podnosi lufe. No-recoil odejmuje go co do ulamka stopnia,
// wiec kierunek pocisku (kat + odrzut) stoi w miejscu, choc odrzut rosnie.
check_recoil(id, const Float:ang[3], const Float:punch[3], bool:spraying)
{
	if (!spraying)
	{
		g_SprayShots[id] = 0;
		g_LastPunch[id] = punch[0];
		return;
	}
	new Float:sum = ang[0] + punch[0];
	if (!g_SprayShots[id])
	{
		g_VMin[id] = g_VMax[id] = sum;
		g_PMin[id] = g_PMax[id] = punch[0];
		g_SprayShots[id] = 1;
	}
	g_VMin[id] = floatmin(g_VMin[id], sum);
	g_VMax[id] = floatmax(g_VMax[id], sum);
	g_PMin[id] = floatmin(g_PMin[id], punch[0]);
	g_PMax[id] = floatmax(g_PMax[id], punch[0]);
	if (punch[0] < g_LastPunch[id] - 0.2) g_SprayShots[id]++;
	g_LastPunch[id] = punch[0];

	if (g_SprayShots[id] < 9) return;
	if (g_PMax[id] - g_PMin[id] >= 2.5 && g_VMax[id] - g_VMin[id] <= 0.35)
	{
		new fact[48];
		formatex(fact, charsmax(fact), "%.1f st. -> %.2f st.", g_PMax[id] - g_PMin[id], g_VMax[id] - g_VMin[id]);
		report(id, M_RECOIL, fact);
	}
	g_SprayShots[id] = 0;
}

check_clicks(id)
{
	new dt = g_Clock[id] - g_ClickLast[id];
	g_ClickLast[id] = g_Clock[id];
	if (dt < 40 || dt > 200) { g_ClickNum[id] = 0; return; }
	g_ClickDt[id][g_ClickNum[id]++] = dt;
	if (g_ClickNum[id] < CLICK_NUM) return;

	new Float:avg, Float:var, i;
	for (i = 0; i < CLICK_NUM; i++) avg += float(g_ClickDt[id][i]);
	avg /= float(CLICK_NUM);
	for (i = 0; i < CLICK_NUM; i++) var += (float(g_ClickDt[id][i]) - avg) * (float(g_ClickDt[id][i]) - avg);
	new Float:sd = floatsqroot(var / float(CLICK_NUM));
	if (sd <= 4.0)
	{
		new fact[48];
		formatex(fact, charsmax(fact), "%d x %.0f ms (+/- %.1f)", CLICK_NUM, avg, sd);
		report(id, M_CLICK, fact);
	}
	g_ClickNum[id] = 0;
}

// Skok w pierwszej klatce po wyladowaniu, wiele razy pod rzad.
check_bhop(id, btn, bool:smooth)
{
	new bool:ground = bool:(pev(id, pev_flags) & FL_ONGROUND);
	if (ground) g_GroundCmds[id] = g_OldGround[id] ? min(g_GroundCmds[id] + 1, 99) : 1;
	g_OldGround[id] = ground;
	if (!ground || !(btn & IN_JUMP) || (g_OldBtn[id] & IN_JUMP)) return;

	static Float:vel[3];
	pev(id, pev_velocity, vel);
	if (g_GroundCmds[id] == 1 && smooth && vel[0] * vel[0] + vel[1] * vel[1] > 22500.0)
	{
		if (++g_Bhop[id] >= BHOP_STREAK)
		{
			new fact[48];
			formatex(fact, charsmax(fact), "%d/%d", g_Bhop[id], g_Bhop[id]);
			report(id, M_BHOP, fact);
			g_Bhop[id] = 0;
		}
	}
	else g_Bhop[id] = 0;
}

check_spin(id)
{
	if (g_Hist[id] > 1) g_YawSum[id] += wrap(g_A0[id][1] - g_A1[id][1]);
	if (g_Clock[id] - g_YawStart[id] < 1000) return;

	new Float:turn = floatabs(g_YawSum[id]);
	g_YawSum[id] = 0.0;
	g_YawStart[id] = g_Clock[id];
	if (turn < 1500.0) { g_SpinSecs[id] = 0; return; }
	if (++g_SpinSecs[id] < 3) return;
	g_SpinSecs[id] = 0;

	new fact[48];
	formatex(fact, charsmax(fact), "%.0f st./s", turn);
	report(id, M_SPIN, fact);
}

// Zegar gracza nie moze isc szybciej niz zegar serwera.
check_speed(id)
{
	new Float:now = get_gametime(), sys = get_systime();
	if (g_SpdReal[id] == 0.0)
	{
		g_SpdReal[id] = now;
		g_SpdSys[id] = sys;
		g_SpdClock[id] = g_Clock[id];
		return;
	}
	// przy zacieciu serwera czas gry zwalnia, dlatego sprawdzamy tez zegar systemowy
	new Float:real = floatmax(now - g_SpdReal[id], float(sys - g_SpdSys[id]) - 1.0);
	if (real < 8.0) return;

	new Float:ratio = float(g_Clock[id] - g_SpdClock[id]) / (real * 1000.0);
	g_SpdSys[id] = sys;
	g_SpdReal[id] = now;
	g_SpdClock[id] = g_Clock[id];
	if (ratio < 1.15) { g_SpdBad[id] = 0; return; }
	if (++g_SpdBad[id] < 2) return;
	g_SpdBad[id] = 0;

	new fact[48];
	formatex(fact, charsmax(fact), "x%.2f", ratio);
	report(id, M_SPEED, fact);
}

// Celownik prowadzi przeciwnika, ktorego zaslania sciana.
public task_Track()
{
	static Float:src[3], Float:ofs[3], Float:dst[3], Float:dir[3], Float:want[3], Float:view[3];
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!g_Watch[id] || !is_user_alive(id)) continue;
		pev(id, pev_origin, src);
		pev(id, pev_view_ofs, ofs);
		xs_vec_add(src, ofs, src);
		pev(id, pev_v_angle, view);

		new found;
		for (new p = 1; p <= g_MaxPlayers && !found; p++)
		{
			if (!is_enemy(id, p)) continue;
			pev(p, pev_origin, dst);
			xs_vec_sub(dst, src, dir);
			new Float:dist = xs_vec_len(dir);
			if (dist < 400.0 || dist > 3000.0) continue;
			vector_to_angle(dir, want);
			want[0] = -want[0];
			if (want[0] < -180.0) want[0] += 360.0;
			if (ang_dist(view, want) > 1.0 + floatatan(16.0 / dist, degrees)) continue;
			engfunc(EngFunc_TraceLine, src, dst, IGNORE_MONSTERS, id, g_Trace);
			new Float:frac;
			get_tr2(g_Trace, TR_flFraction, frac);
			if (frac < 0.95) found = p;
		}
		if (!found) { g_TrackWho[id] = 0; continue; }
		if (g_TrackWho[id] != found)
		{
			g_TrackWho[id] = found;
			g_TrackTicks[id] = 0;
			g_TrackTurn[id] = 0.0;
			g_TrackYaw[id] = view[1];
		}
		g_TrackTicks[id]++;
		g_TrackTurn[id] += floatabs(wrap(view[1] - g_TrackYaw[id]));
		g_TrackYaw[id] = view[1];
		if (g_TrackTicks[id] >= 13 && g_TrackTurn[id] >= 8.0)
		{
			new fact[48];
			formatex(fact, charsmax(fact), "%.1f s", g_TrackTicks[id] * 0.1);
			report(id, M_WALL, fact);
			g_TrackWho[id] = 0;
		}
	}
}

public ev_Death()
{
	new k = read_data(1), v = read_data(2), hs = read_data(3);
	if (k < 1 || k > g_MaxPlayers || k == v || !g_Watch[k]) return;

	new w[24];
	read_data(4, w, charsmax(w));
	if (equal(w, "knife") || equal(w, "grenade")) return;
	g_AllKills[k]++;
	if (hs) g_AllHS[k]++;
	if (hs && g_FreshNow[k] && g_Delta[k] >= 20.0 && g_Hist[k] > 30) g_SnapWait[k] = true;

	if (equal(w, "awp") || equal(w, "m3") || equal(w, "xm1014")) return;
	g_Kills[k]++;
	if (hs) g_HS[k]++;
	if (g_Kills[k] < HS_MIN_KILLS) return;
	if (g_HS[k] * 100 >= g_Kills[k] * 85)
	{
		new fact[48];
		formatex(fact, charsmax(fact), "%d/%d", g_HS[k], g_Kills[k]);
		report(k, M_HS, fact);
	}
	g_Kills[k] = g_HS[k] = 0;
}

/* ---------------- Dowody ---------------- */

Float:total(id)
{
	new Float:s;
	for (new m = 0; m < MODULES; m++) s += floatmin(g_Pts[id][m], g_Cap[m]);
	return s;
}

level_of(Float:s) return s >= LEVEL_STRONG ? 2 : (s >= LEVEL_ALERT ? 1 : 0);

report(id, m, const fact[])
{
	if (!(g_ModFlags & (1 << m))) return;

	new ping, loss;
	get_user_ping(id, ping, loss);
	if (loss > 10 && m != M_ANGLES && m != M_FILE) return;    // lacze gubi pakiety, pomiar niepewny

	g_Pts[id][m] = floatmin(g_Pts[id][m] + g_Weight[m], g_Cap[m]);
	g_Hits[id][m]++;
	copy(g_Fact[id][m], charsmax(g_Fact[][]), fact);

	new Float:sum = total(id), lvl = level_of(sum);
	new name[32], auth[36], map[32];
	get_user_name(id, name, charsmax(name));
	get_user_authid(id, auth, charsmax(auth));
	get_mapname(map, charsmax(map));
	write_log("[%s] ^"%s<%s>^" %L: %s | punkty %.0f | ping %d, straty %d%%", map, name, auth, LANG_SERVER, g_ModKey[m], fact, sum, ping, loss);

	if (lvl <= g_Level[id]) return;
	g_Level[id] = lvl;
	if (!g_Case[id])
	{
		g_Case[id] = vault_num("sprawa") + 1;
		vault_set("sprawa", g_Case[id]);
	}
	write_log("SPRAWA #%d ^"%s<%s>^" poziom %d, punkty %.0f", g_Case[id], name, auth, lvl, sum);
	alert_admins(id, name, sum);

	if (lvl == 2 && get_pcvar_num(cvAutoBan))
	{
		new reason[64];
		formatex(reason, charsmax(reason), "%L", LANG_SERVER, "TRY_AUTO_REASON", g_Case[id]);
		punish(id, get_pcvar_num(cvAutoBanTime), reason);
	}
}

alert_admins(id, const name[], Float:sum)
{
	new facts[128];
	for (new a = 1; a <= g_MaxPlayers; a++)
	{
		if (!is_user_connected(a) || !is_staff(a)) continue;
		facts_text(id, a, facts, charsmax(facts), 3);
		client_print_color(a, id, "%L", a, "TRY_ALERT", g_Case[id], name, floatround(sum), facts);
	}
}

bool:is_staff(id)
{
	new f[16];
	get_pcvar_string(cvAdminFlag, f, charsmax(f));
	return bool:(get_user_flags(id) & read_flags(f));
}

// najmocniejsze dowody jako tekst w jezyku czytajacego
facts_text(id, reader, out[], len, limit)
{
	new bool:used[MODULES], pos, name[40];
	out[0] = 0;
	for (new n = 0; n < limit; n++)
	{
		new best = -1;
		for (new m = 0; m < MODULES; m++)
			if (!used[m] && g_Pts[id][m] >= 1.0 && (best == -1 || g_Pts[id][m] > g_Pts[id][best])) best = m;
		if (best == -1) break;
		used[best] = true;
		formatex(name, charsmax(name), "%L", reader, g_ModKey[best]);
		pos += formatex(out[pos], len - pos, "%s%s", pos ? ", " : "", name);
		if (g_Hits[id][best] > 1) pos += formatex(out[pos], len - pos, " x%d", g_Hits[id][best]);
	}
	return pos;
}

public task_Decay()
{
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!g_Watch[id]) continue;
		for (new m = 0; m < MODULES; m++) g_Pts[id][m] *= DECAY;
		// zapas 30%, zeby punkty na granicy progu nie wywolywaly alarmu w kolko
		new low = level_of(total(id) / 0.7);
		if (low < g_Level[id]) g_Level[id] = low;
	}
}

write_log(const fmt[], any:...)
{
	new line[320], file[32];
	vformat(line, charsmax(line), fmt, 2);
	get_time("trybunal_%Y%m%d.log", file, charsmax(file));
	log_to_file(file, "%s", line);
}

/* ---------------- Kary ---------------- */

punish(id, minutes, const reason[])
{
	new cmd[192], num[12], safe[64];
	copy(safe, charsmax(safe), reason);
	for (new i = 0; safe[i]; i++)
		if (safe[i] == '"' || safe[i] == ''' || safe[i] == ';' || safe[i] == '%') safe[i] = ' ';

	get_pcvar_string(cvBanCmd, cmd, charsmax(cmd));
	replace_string(cmd, charsmax(cmd), "'", "^"");
	num_to_str(get_user_userid(id), num, charsmax(num));
	replace_string(cmd, charsmax(cmd), "%userid%", num);
	num_to_str(minutes, num, charsmax(num));
	replace_string(cmd, charsmax(cmd), "%minutes%", num);
	replace_string(cmd, charsmax(cmd), "%reason%", safe);
	server_cmd("%s", cmd);
	write_log("BAN: %s", cmd);

	// gdyby system banow nie wyrzucil gracza (np. brak polaczenia z baza)
	remove_task(id + TASK_KICK);
	set_task(12.0, "task_Kick", id + TASK_KICK);
}

public task_Kick(taskid)
{
	new id = taskid - TASK_KICK;
	if (is_user_connected(id)) server_cmd("kick #%d ^"%L^"", get_user_userid(id), id, "TRY_KICK_BANNED");
}

// trybunal_plik <#userid> <1-3> <nazwa czita> <plik> [suma md5] - wywoluje ReChecker
// 1 = tylko dowody, 2 = wyrzucenie, 3 = znany plik czita (kara z trybunal_plik_kara)
public cmd_File()
{
	new a1[16], a2[4], cheat[32], path[64], sum[36];
	read_argv(1, a1, charsmax(a1));
	read_argv(2, a2, charsmax(a2));
	read_argv(3, cheat, charsmax(cheat));
	read_argv(4, path, charsmax(path));
	read_argv(5, sum, charsmax(sum));    // starsza lista ReCheckera nie podaje sumy

	new userid = str_to_num(a1[a1[0] == '#' ? 1 : 0]), kind = str_to_num(a2);
	new id = find_player_ex(FindPlayer_MatchUserId | FindPlayer_IncludeConnecting, userid);
	if (!id) return PLUGIN_HANDLED;

	new name[32], auth[36];
	get_user_name(id, name, charsmax(name));
	get_user_authid(id, auth, charsmax(auth));
	write_log("PLIK ^"%s<%s>^" %s (%s), suma %s, rodzaj %d", name, auth, cheat, path, sum[0] ? sum : "brak", kind);

	new data[FILE_DATA];
	data[0] = userid;
	data[1] = kind;
	copy(data[2], 31, cheat);
	copy(data[FILE_PATH], 63, path);
	// ReChecker sprawdza pliki przy wchodzeniu, wiec czekamy, az gracz bedzie w grze
	set_task(1.0, "task_File", 0, data, sizeof data);
	return PLUGIN_HANDLED;
}

public task_File(data[])
{
	new id = find_player_ex(FindPlayer_MatchUserId | FindPlayer_IncludeConnecting, data[0]);
	if (!id) return;
	if (!is_user_connected(id))
	{
		set_task(1.0, "task_File", 0, data, FILE_DATA);
		return;
	}
	if (is_user_admin(id) && (get_user_flags(id) & ADMIN_IMMUNITY)) return;

	if (data[1] == 1)
	{
		// zwykla nazwa pliku to jeszcze nie dowod: polowa tego, co potrzeba do alarmu
		g_Pts[id][M_FILE] = floatmax(Float:g_Pts[id][M_FILE], 30.0);
		g_Hits[id][M_FILE] = 1;
		copy(g_Fact[id][M_FILE], charsmax(g_Fact[][]), data[2]);
		tell_file(id, data[FILE_PATH], data[1], "TRY_FILE_NONE");
		return;
	}
	report(id, M_FILE, data[2]);
	if (data[1] >= 3 && get_pcvar_num(cvFileAction) == 2)
	{
		new reason[64];
		formatex(reason, charsmax(reason), "%L", LANG_SERVER, "TRY_FILE_REASON", data[2]);
		tell_file(id, data[FILE_PATH], data[1], "TRY_FILE_BAN", get_pcvar_num(cvFileBanTime));
		punish(id, get_pcvar_num(cvFileBanTime), reason);
	}
	else if (!get_pcvar_num(cvFileAction))
		tell_file(id, data[FILE_PATH], data[1], "TRY_FILE_NONE");
	else
	{
		tell_file(id, data[FILE_PATH], data[1], "TRY_FILE_KICKED");
		server_cmd("kick #%d ^"%L^"", data[0], id, "TRY_FILE_KICK", data[2]);
	}
}

// mowi adminom, jaki plik znaleziono i co zrobil serwer
tell_file(id, const path[], kind, const action[], minutes = 0)
{
	new name[32], file[48], what[48], sure[48];
	get_user_name(id, name, charsmax(name));
	copy(file, charsmax(file), path);
	replace_string(file, charsmax(file), "../", "");
	write_log("KARA ^"%s^" %s, plik %s, rodzaj %d, minut %d", name, action, file, kind, minutes);

	for (new a = 1; a <= g_MaxPlayers; a++)
	{
		if (!is_user_connected(a) || !is_staff(a)) continue;
		if (minutes) formatex(what, charsmax(what), "%L", a, action, minutes);
		else formatex(what, charsmax(what), "%L", a, action);
		formatex(sure, charsmax(sure), "%L", a, kind >= 3 ? "TRY_FILE_SUM" : "TRY_FILE_NAME");
		client_print_color(a, id, "%L", a, "TRY_FILE_ADMIN", name, what, file, sure);
	}
}

/* ---------------- Komendy ---------------- */

public cmd_Say(id)
{
	new msg[32];
	read_args(msg, charsmax(msg));
	remove_quotes(msg);
	trim(msg);
	if (msg[0] != '/') return PLUGIN_CONTINUE;

	if (equali(msg, "/voteban") || equali(msg, "/vote ban") || equali(msg, "/trybunal")) { start_menu(id); return PLUGIN_HANDLED; }
	if (equali(msg, "/tak") || equali(msg, "/yes")) { cast(id, true); return PLUGIN_HANDLED; }
	if (equali(msg, "/nie") || equali(msg, "/no")) { cast(id, false); return PLUGIN_HANDLED; }
	if (equali(msg, "/podejrzani") && is_staff(id)) { client_cmd(id, "amx_trybunal"); return PLUGIN_HANDLED; }
	if (equali(msg, "/anuluj") && is_staff(id)) { cancel_vote(id); return PLUGIN_HANDLED; }
	return PLUGIN_CONTINUE;
}

public cmd_Report(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;

	new arg[32], only;
	if (read_argc() > 1)
	{
		read_argv(1, arg, charsmax(arg));
		only = cmd_target(id, arg, CMDTARGET_ALLOW_SELF);
		if (!only) return PLUGIN_HANDLED;
	}
	new shown, name[32], auth[36];
	for (new p = 1; p <= g_MaxPlayers; p++)
	{
		if (!g_Watch[p] || (only && p != only)) continue;
		new Float:s = total(p);
		if (!only && s < 5.0) continue;
		shown++;
		get_user_name(p, name, charsmax(name));
		get_user_authid(p, auth, charsmax(auth));
		console_print(id, "%L", id, "TRY_REP_HEAD", name, auth, floatround(s), g_AllHS[p], g_AllKills[p]);
		for (new m = 0; m < MODULES; m++)
			if (g_Pts[p][m] >= 1.0)
				console_print(id, "   %L x%d: %s", id, g_ModKey[m], g_Hits[p][m], g_Fact[p][m]);
		if (id && s >= LEVEL_ALERT)
		{
			new facts[128];
			facts_text(p, id, facts, charsmax(facts), 3);
			client_print_color(id, p, "%L", id, "TRY_ALERT", g_Case[p], name, floatround(s), facts);
		}
	}
	if (!shown) console_print(id, "%L", id, "TRY_REP_NONE");
	if (id) client_print_color(id, print_team_default, "%L", id, shown ? "TRY_REP_CHAT" : "TRY_REP_CHAT0", shown);
	return PLUGIN_HANDLED;
}

public cmd_Clear(id, level, cid)
{
	if (!cmd_access(id, level, cid, 2)) return PLUGIN_HANDLED;
	new arg[32], p;
	read_argv(1, arg, charsmax(arg));
	p = cmd_target(id, arg, CMDTARGET_ALLOW_SELF);
	if (!p) return PLUGIN_HANDLED;
	for (new m = 0; m < MODULES; m++) { g_Pts[p][m] = 0.0; g_Hits[p][m] = 0; }
	g_Level[p] = 0;
	console_print(id, "OK");
	return PLUGIN_HANDLED;
}

public cmd_Cancel(id, level, cid)
{
	if (cmd_access(id, level, cid, 1)) cancel_vote(id);
	return PLUGIN_HANDLED;
}

/* ---------------- Glosowanie ---------------- */

// Opcjonalnie: inna wtyczka moze zglosic "cichego admina". Bez niej nic sie nie zmienia.
native bool:klasyk_is_silent_admin(id);

public plugin_natives() set_native_filter("native_filter");

public native_filter(const name[], index, trap)
	return (!trap && equal(name, "klasyk_is_silent_admin")) ? PLUGIN_HANDLED : PLUGIN_CONTINUE;

bool:is_silent(id)
	return LibraryExists("klasykcs_admin", LibType_Library) && klasyk_is_silent_admin(id);

bool:is_real(id) return is_user_connected(id) && g_Watch[id];

bool:long_enough(id) return get_gametime() - g_Joined[id] >= get_pcvar_num(cvVoteMinStay) * 60.0;

count_voters(target)
{
	new n;
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (i != target && is_real(i) && long_enough(i)) n++;
	return n;
}

// zwraca true, gdy gracz moze teraz zaczac glosowanie
bool:may_start(id)
{
	new key[36], vk[48], Float:now = get_gametime();
	if (!get_pcvar_num(cvVote)) return false;
	if (g_VoteOn) { client_print_color(id, print_team_default, "%L", id, "TRY_E_RUNNING"); return false; }
	if (!long_enough(id)) { client_print_color(id, print_team_default, "%L", id, "TRY_E_STAY", get_pcvar_num(cvVoteMinStay)); return false; }
	if (now < g_NextVote || now < g_PlayerNext[id])
	{
		client_print_color(id, print_team_default, "%L", id, "TRY_E_WAIT", floatround(floatmax(g_NextVote, g_PlayerNext[id]) - now, floatround_ceil));
		return false;
	}
	player_key(id, key, charsmax(key));
	formatex(vk, charsmax(vk), "stop_%s", key);
	if (vault_num(vk) > get_systime()) { client_print_color(id, print_team_default, "%L", id, "TRY_E_FALSE"); return false; }
	if (count_voters(0) < get_pcvar_num(cvVoteMinPlayers))
	{
		client_print_color(id, print_team_default, "%L", id, "TRY_E_FEW", get_pcvar_num(cvVoteMinPlayers));
		return false;
	}
	return true;
}

start_menu(id)
{
	if (!may_start(id)) return;
	new t[64], info[4];
	formatex(t, charsmax(t), "%L", id, "TRY_MENU_REASON");
	new menu = menu_create(t, "menu_Reason");
	for (new i = 0; i < sizeof g_ReasonKey; i++)
	{
		formatex(t, charsmax(t), "%L", id, g_ReasonKey[i]);
		num_to_str(i, info, charsmax(info));
		menu_additem(menu, t, info);
	}
	menu_props(menu, id);
	menu_display(id, menu);
}

menu_props(menu, id)
{
	new t[24];
	formatex(t, charsmax(t), "%L", id, "TRY_EXIT"); menu_setprop(menu, MPROP_EXITNAME, t);
	formatex(t, charsmax(t), "%L", id, "TRY_BACK"); menu_setprop(menu, MPROP_BACKNAME, t);
	formatex(t, charsmax(t), "%L", id, "TRY_NEXT"); menu_setprop(menu, MPROP_NEXTNAME, t);
}

public menu_Reason(id, menu, item)
{
	menu_destroy(menu);
	if (item < 0 || !is_user_connected(id)) return PLUGIN_HANDLED;
	g_PickReason[id] = item;

	new t[64], info[8];
	formatex(t, charsmax(t), "%L", id, "TRY_MENU_PLAYER");
	new list = menu_create(t, "menu_Player");
	for (new p = 1; p <= g_MaxPlayers; p++)
	{
		if (p == id || !is_real(p)) continue;
		// brak cichego admina na liscie by go zdradzil, wiec jest na niej jak kazdy
		if ((get_user_flags(p) & ADMIN_IMMUNITY) && !is_silent(p)) continue;
		get_user_name(p, t, charsmax(t));
		num_to_str(get_user_userid(p), info, charsmax(info));
		menu_additem(list, t, info);
	}
	menu_props(list, id);
	menu_display(id, list);
	return PLUGIN_HANDLED;
}

public menu_Player(id, menu, item)
{
	if (item < 0 || !is_user_connected(id)) { menu_destroy(menu); return PLUGIN_HANDLED; }
	new info[8], acc, cb;
	menu_item_getinfo(menu, item, acc, info, charsmax(info), _, _, cb);
	menu_destroy(menu);
	new p = find_player("k", str_to_num(info));
	if (p && is_real(p) && may_start(id)) begin_vote(id, p, g_PickReason[id]);
	return PLUGIN_HANDLED;
}

begin_vote(id, p, reason)
{
	new until;
	player_key(p, g_VoteKey, charsmax(g_VoteKey));
	if ((get_user_flags(p) & ADMIN_IMMUNITY) || (TrieGetCell(g_Cleared, g_VoteKey, until) && until > get_systime()))
	{
		client_print_color(id, print_team_default, "%L", id, "TRY_E_CLEARED");
		return;
	}
	player_key(id, g_VoteStarterKey, charsmax(g_VoteStarterKey));
	get_user_name(p, g_VoteName, charsmax(g_VoteName));

	g_VoteOn = true;
	g_VoteTarget = p;
	g_VoteStarter = id;
	g_VoteReason = reason;
	g_VoteYes = g_VoteNo = g_VoteAll = 0;
	g_VoteLeft = get_pcvar_num(cvVoteTime);

	// prog zalezy od dowodow: mocne -15 pkt proc., brak dowodow przy zarzucie czitowania +10
	new Float:s = total(p);
	g_VoteRatio = get_pcvar_num(cvVoteRatio);
	if (reason == 0)
	{
		if (s >= LEVEL_ALERT) g_VoteRatio -= 15;
		else if (s < 10.0) g_VoteRatio += 10;
	}
	g_VoteRatio = clamp(g_VoteRatio, 51, 95);

	new i;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		g_Voted[i] = false;
		g_Voter[i] = (i != p && is_real(i) && long_enough(i));
		if (g_Voter[i]) g_VoteAll++;
	}
	g_VoteNeed = max(get_pcvar_num(cvVoteMinYes), (g_VoteAll * get_pcvar_num(cvVoteQuorum) + 99) / 100);

	new name[32];
	get_user_name(id, name, charsmax(name));
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || is_user_bot(i)) continue;
		client_print_color(i, print_team_default, "%L", i, "TRY_START", name, g_VoteName, i, g_ReasonKey[reason]);
		if (is_staff(i)) client_print_color(i, print_team_default, "%L", i, "TRY_START_ADMIN");
		if (g_Voter[i] && i != id) vote_menu(i, Float:s);
	}
	write_log("GLOSOWANIE: ^"%s<%s>^" oskarza ^"%s<%s>^" (%L), punkty %.0f, prog %d%%", name, g_VoteStarterKey, g_VoteName, g_VoteKey, LANG_SERVER, g_ReasonKey[reason], s, g_VoteRatio);
	cast(id, true);
	set_task(1.0, "task_Vote", TASK_VOTE, _, _, "b");
}

// Klawisze 8 i 9, zeby zmiana broni (1-5) w trakcie walki nie oddala glosu.
vote_menu(id, Float:s)
{
	new menu, keys;
	if (get_user_menu(id, menu, keys)) return;    // nie zamykamy otwartego menu, zostaje /tak i /nie

	new body[384], facts[128], len;
	len = formatex(body, charsmax(body), "%L", id, "TRY_V_TITLE", g_VoteName, id, g_ReasonKey[g_VoteReason]);
	if (g_VoteReason == 0)
	{
		if (facts_text(g_VoteTarget, id, facts, charsmax(facts), 3))
			len += formatex(body[len], charsmax(body) - len, "%L", id, "TRY_V_FACTS", min(floatround(s), 100), facts);
		else len += formatex(body[len], charsmax(body) - len, "%L", id, "TRY_V_NOFACTS");
		if (g_AllKills[g_VoteTarget])
			len += formatex(body[len], charsmax(body) - len, "%L", id, "TRY_V_HS", g_AllHS[g_VoteTarget], g_AllKills[g_VoteTarget]);
	}
	formatex(body[len], charsmax(body) - len, "%L", id, "TRY_V_KEYS");
	show_menu(id, MENU_KEY_8 | MENU_KEY_9, body, g_VoteLeft, MENU_VOTE);
}

public menu_Vote(id, key)
{
	cast(id, key == 7);
	return PLUGIN_HANDLED;
}

cast(id, bool:yes)
{
	if (!g_VoteOn) return;
	if (!g_Voter[id] || g_Voted[id]) { client_print_color(id, print_team_default, "%L", id, g_Voted[id] ? "TRY_E_VOTED" : "TRY_E_NOVOTE"); return; }
	g_Voted[id] = true;
	if (yes) g_VoteYes++;
	else g_VoteNo++;
	client_print_color(id, print_team_default, "%L", id, yes ? "TRY_YOU_YES" : "TRY_YOU_NO");
}

public task_Vote()
{
	g_VoteLeft--;
	if (g_VoteLeft <= 0 || g_VoteYes + g_VoteNo >= g_VoteAll) { end_vote(); return; }

	set_hudmessage(255, 200, 0, -1.0, 0.16, 0, 0.0, 1.1, 0.0, 0.0, -1);
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (is_user_connected(i) && !is_user_bot(i))
			ShowSyncHudMsg(i, g_Sync, "%L", i, "TRY_HUD", g_VoteName, g_VoteYes, g_VoteNo, g_VoteNeed, g_VoteRatio, g_VoteLeft);
}

stop_vote()
{
	g_VoteOn = false;
	remove_task(TASK_VOTE);
	g_NextVote = get_gametime() + get_pcvar_num(cvVoteDelay);
}

cancel_vote(id)
{
	if (!g_VoteOn) return;
	new name[32];
	if (id) get_user_name(id, name, charsmax(name));
	else copy(name, charsmax(name), "Serwer");
	stop_vote();
	client_print_color(0, print_team_default, "%L", LANG_PLAYER, "TRY_CANCELLED", id && is_silent(id) ? "Serwer" : name);
	write_log("GLOSOWANIE przerwane przez %s", name);
}

end_vote()
{
	stop_vote();
	new sum = g_VoteYes + g_VoteNo, minutes = get_pcvar_num(cvBanTime);
	new pct = sum ? g_VoteYes * 100 / sum : 0;
	new bool:guilty = g_VoteYes >= g_VoteNeed && pct >= g_VoteRatio;
	new vk[48];
	write_log("WYROK: %s, ^"%s<%s>^" za %d, przeciw %d, uprawnionych %d", guilty ? "winny" : "niewinny", g_VoteName, g_VoteKey, g_VoteYes, g_VoteNo, g_VoteAll);

	if (guilty)
	{
		client_print_color(0, print_team_default, "%L", LANG_PLAYER, "TRY_GUILTY", g_VoteName, g_VoteYes, g_VoteNo, minutes);
		if (g_VoteTarget && is_user_connected(g_VoteTarget))
		{
			new reason[64], what[32];
			formatex(what, charsmax(what), "%L", LANG_SERVER, g_ReasonKey[g_VoteReason]);
			formatex(reason, charsmax(reason), "%L", LANG_SERVER, "TRY_VOTE_REASON", what);
			punish(g_VoteTarget, minutes, reason);
		}
		else
		{
			formatex(vk, charsmax(vk), "ban_%s", g_VoteKey);
			vault_set(vk, get_systime() + minutes * 60);
		}
		return;
	}

	client_print_color(0, print_team_default, "%L", LANG_PLAYER, "TRY_INNOCENT", g_VoteName, g_VoteYes, g_VoteNo);
	TrieSetCell(g_Cleared, g_VoteKey, get_systime() + 900);
	if (g_VoteStarter) g_PlayerNext[g_VoteStarter] = get_gametime() + 600.0;

	// falszywe oskarzenie: glosowali prawie wszyscy przeciw
	if (sum < 4 || pct > 30) return;
	formatex(vk, charsmax(vk), "zle_%s", g_VoteStarterKey);
	new bad = vault_num(vk) + 1;
	if (bad >= get_pcvar_num(cvFalseMax))
	{
		vault_set(vk, 0);
		formatex(vk, charsmax(vk), "stop_%s", g_VoteStarterKey);
		vault_set(vk, get_systime() + 86400);
		if (g_VoteStarter) client_print_color(g_VoteStarter, print_team_default, "%L", g_VoteStarter, "TRY_E_FALSE");
	}
	else vault_set(vk, bad);
}
