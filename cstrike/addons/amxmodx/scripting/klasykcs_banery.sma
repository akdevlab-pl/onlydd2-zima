/*
 * KlasykCS.pl - banery na scianach de_dust2
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * 4 banery "KLASYK CS.PL" (T Spawn, wejscie do tuneli, Long, CT Spawn) i 8 napisow
 * z tytulami stref (Krol Longa, Straznik A...). Kto wyceluje w napis strefy, widzi
 * na HUD, kto teraz nosi ten tytul (dane z klasykcs_dd2.amxx, jesli dziala).
 *
 * Mapa .bsp nie jest zmieniana: banery to sprite'y wieszane przez serwer, bez
 * kolizji i nad glowami graczy.
 *
 * Pliki: sprites/klasykcs/klasyk_baner.spr, sprites/klasykcs/klasyk_strefy.spr
 * Dziala na de_dust2 i de_dust2_snow. Bez plikow albo na innej mapie nic nie robi.
 *
 * Cvary: klasyk_banery 1 (0 = ukryj wszystko), klasyk_banery_hud 1
 * Admin (ADMIN_RCON): amx_banery <0|1>
 *
 * Wymaga: AMX Mod X 1.10, modul fakemeta
 */

#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#define PLUGIN  "KlasykCS Banery"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define SPR_BANER  "sprites/klasykcs/klasyk_baner.spr"
#define SPR_STREFY "sprites/klasykcs/klasyk_strefy.spr"

#define BANER_W   512.0
#define STREFY_W  256.0
#define OFFSET    2.0       // odstep od sciany, zeby tekstury nie migaly
#define HUD_RANGE 900.0

#define NONE -1             // baner glowny, bez strefy

enum _:SIGN
{
	S_ZONE,                 // numer strefy = klatka sprite'a (kolejnosc jak w klasykcs_dd2)
	Float:S_X, Float:S_Y, Float:S_Z,   // srodek na scianie
	Float:S_NX, Float:S_NY,            // normalna sciany (w strone gracza)
	Float:S_W,                         // szerokosc w jednostkach, wysokosc = 1/4
	S_R, S_G, S_B                      // przyciemnienie do swiatla w tym miejscu
};

new const g_Sign[][SIGN] = {
	{ NONE,  -732.0, -1024.0, 260.0,  0.0,  1.0, 320.0, 184, 179, 173 },   // T Spawn
	{ NONE, -1632.0,   704.0, 256.0,  0.0, -1.0, 384.0, 255, 255, 255 },   // wejscie do tuneli
	{ NONE,  1792.0,  2048.0, 192.0, -1.0,  0.0, 384.0, 255, 255, 255 },   // Long
	{ NONE,   304.0,  2048.0,  -2.0,  0.0,  1.0, 224.0, 107,  97,  87 },   // CT Spawn
	{ 0,  1792.0,   688.0, 204.0, -1.0,  0.0, 184.0, 255, 255, 255 },      // Long A
	{ 1,  1132.0,  3072.0, 264.0,  0.0, -1.0, 208.0, 255, 255, 255 },      // Bombsite A
	{ 2,   364.0,  2752.0, 240.0,  0.0, -1.0, 208.0, 255, 255, 255 },      // Short A
	{ 3,  -192.0,  1600.0, 160.0,  0.0, -1.0, 208.0, 255, 255, 255 },      // Mid
	{ 4, -1344.0,  1952.0, 144.0, -1.0,  0.0, 184.0, 255, 255, 255 },      // Bombsite B
	{ 5, -1408.0,   604.0, 168.0, -1.0,  0.0, 176.0, 255, 255, 255 },      // Tunele
	{ 6,   236.0,   480.0, 190.0,  0.0, -1.0, 208.0, 255, 255, 255 },      // T Spawn
	{ 7, -1280.0,  2408.0, 152.0,  1.0,  0.0, 208.0, 255, 255, 255 }       // CT Spawn
};

new const g_ZoneName[][] = {
	"Long A", "Bombsite A", "Short A", "Mid", "Bombsite B", "Tunele", "T Spawn", "CT Spawn"
};

new const g_ZoneTitle[][] = {
	"Król Longa", "Strażnik A", "Władca Shorta", "Władca Mida",
	"Strażnik B", "Pan Tuneli", "Pogromca T Spawnu", "Obrońca CT"
};

new g_Ent[sizeof g_Sign];
new Float:g_Shift[3];           // przesuniecie mapy wzgledem de_dust2
new bool:g_Ready, bool:g_NoLeader;
new g_MaxPlayers, g_HudSync;
new cvOn, cvHud;

// z klasykcs_dd2.amxx: liczba fragow lidera strefy (0 = tytul wolny), last = 1, gdy tytul z zeszlego tygodnia
native klasyk_get_zone_leader(zone, name[], len, &last);

public plugin_natives()
{
	set_native_filter("native_filter");
}

public native_filter(const name[], index, trap)
{
	if (!equal(name, "klasyk_get_zone_leader")) return PLUGIN_CONTINUE;
	if (trap) g_NoLeader = true;   // brak klasykcs_dd2 albo starsza wersja bez tej funkcji
	return PLUGIN_HANDLED;
}

public plugin_precache()
{
	new map[32];
	get_mapname(map, charsmax(map));
	if (equali(map, "de_dust2_snow"))
	{
		// ten sam uklad co de_dust2, ale cala mapa stoi w innym miejscu
		g_Shift[0] = 448.0;
		g_Shift[1] = -1248.0;
		g_Shift[2] = -448.0;
	}
	else if (!equali(map, "de_dust2")) return;

	// precache_model bez pliku wywraca serwer, dlatego najpierw sprawdzamy
	if (!file_exists(SPR_BANER) || !file_exists(SPR_STREFY))
	{
		log_amx("Brak plikow %s / %s - banery wylaczone.", SPR_BANER, SPR_STREFY);
		return;
	}

	precache_model(SPR_BANER);
	precache_model(SPR_STREFY);
	g_Ready = true;
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvOn  = register_cvar("klasyk_banery", "1");
	cvHud = register_cvar("klasyk_banery_hud", "1");
	register_concmd("amx_banery", "cmd_Toggle", ADMIN_RCON, "<0|1> - chowa / pokazuje banery");

	if (!g_Ready) return;

	g_MaxPlayers = get_maxplayers();
	g_HudSync = CreateHudSyncObj();
}

// po wczytaniu amxx.cfg, zeby cvary mialy juz swoje wartosci
public plugin_cfg()
{
	if (!g_Ready) return;

	for (new i = 0; i < sizeof g_Sign; i++) make_sign(i);
	apply_visibility();
	set_task(0.5, "task_Look", .flags = "b");
}

make_sign(i)
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
	if (!pev_valid(ent)) return;
	g_Ent[i] = ent;

	new bool:zone = g_Sign[i][S_ZONE] != NONE;
	new Float:nx = g_Sign[i][S_NX], Float:ny = g_Sign[i][S_NY], Float:w = g_Sign[i][S_W];

	set_pev(ent, pev_classname, "klasyk_baner");
	engfunc(EngFunc_SetModel, ent, zone ? SPR_STREFY : SPR_BANER);
	set_pev(ent, pev_solid, SOLID_NOT);
	set_pev(ent, pev_movetype, MOVETYPE_NONE);
	set_pev(ent, pev_scale, w / (zone ? STREFY_W : BANER_W));
	set_pev(ent, pev_frame, zone ? float(g_Sign[i][S_ZONE]) : 0.0);
	set_pev(ent, pev_framerate, 0.0);

	new Float:color[3];
	color[0] = float(g_Sign[i][S_R]);
	color[1] = float(g_Sign[i][S_G]);
	color[2] = float(g_Sign[i][S_B]);
	set_pev(ent, pev_rendermode, kRenderTransAlpha);
	set_pev(ent, pev_renderamt, 255.0);
	set_pev(ent, pev_rendercolor, color);

	// sprite "oriented" patrzy w glab sciany, inaczej napis bylby lustrzany
	new Float:ang[3];
	ang[1] = floatatan2(-ny, -nx, degrees);
	set_pev(ent, pev_angles, ang);

	// rozmiar na cala szerokosc: serwer wysyla baner, gdy widac dowolny jego kawalek
	new Float:mins[3], Float:maxs[3];
	maxs[0] = floatabs(ny) * w * 0.5 + 1.0;
	maxs[1] = floatabs(nx) * w * 0.5 + 1.0;
	maxs[2] = w * 0.125;
	for (new a = 0; a < 3; a++) mins[a] = -maxs[a];
	engfunc(EngFunc_SetSize, ent, mins, maxs);

	new Float:org[3];
	org[0] = g_Sign[i][S_X] + g_Shift[0] + nx * OFFSET;
	org[1] = g_Sign[i][S_Y] + g_Shift[1] + ny * OFFSET;
	org[2] = g_Sign[i][S_Z] + g_Shift[2];
	engfunc(EngFunc_SetOrigin, ent, org);
}

apply_visibility()
{
	new bool:on = get_pcvar_num(cvOn) != 0;
	for (new i = 0; i < sizeof g_Sign; i++)
	{
		if (!pev_valid(g_Ent[i])) continue;
		new eff = pev(g_Ent[i], pev_effects);
		set_pev(g_Ent[i], pev_effects, on ? (eff & ~EF_NODRAW) : (eff | EF_NODRAW));
	}
}

public cmd_Toggle(id, level, cid)
{
	if (!cmd_access(id, level, cid, 2)) return PLUGIN_HANDLED;

	new arg[4];
	read_argv(1, arg, charsmax(arg));
	set_pcvar_num(cvOn, str_to_num(arg) ? 1 : 0);
	if (g_Ready) apply_visibility();
	console_print(id, "[KlasykCS] Banery: %s", !g_Ready ? "brak plikow albo inna mapa" : get_pcvar_num(cvOn) ? "widoczne" : "ukryte");
	return PLUGIN_HANDLED;
}

/* ---------------- Podpis przy celowaniu ---------------- */

public task_Look()
{
	if (!get_pcvar_num(cvOn) || !get_pcvar_num(cvHud)) return;

	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || is_user_bot(id)) continue;
		new i = sign_in_sight(id);
		if (i >= 0) show_leader(id, g_Sign[i][S_ZONE]);
	}
}

// numer napisu strefy, w ktory patrzy gracz, albo -1
sign_in_sight(id)
{
	new Float:eye[3], Float:ofs[3], Float:ang[3], Float:dir[3];
	pev(id, pev_origin, eye);
	pev(id, pev_view_ofs, ofs);
	pev(id, pev_v_angle, ang);
	for (new a = 0; a < 3; a++) eye[a] += ofs[a];
	angle_vector(ang, ANGLEVECTOR_FORWARD, dir);
	for (new a = 0; a < 3; a++) eye[a] -= g_Shift[a];   // liczymy we wspolrzednych de_dust2

	for (new i = 0; i < sizeof g_Sign; i++)
	{
		if (g_Sign[i][S_ZONE] == NONE) continue;

		new Float:nx = g_Sign[i][S_NX], Float:ny = g_Sign[i][S_NY];
		new Float:dist = (eye[0] - g_Sign[i][S_X]) * nx + (eye[1] - g_Sign[i][S_Y]) * ny;
		new Float:toward = -(dir[0] * nx + dir[1] * ny);
		if (dist <= 0.0 || toward < 0.1) continue;

		new Float:t = dist / toward;
		if (t > HUD_RANGE) continue;

		new Float:hit[3];
		for (new a = 0; a < 3; a++) hit[a] = eye[a] + dir[a] * t;

		new Float:half = g_Sign[i][S_W] * 0.5;
		if (floatabs((hit[0] - g_Sign[i][S_X]) * ny) + floatabs((hit[1] - g_Sign[i][S_Y]) * nx) > half) continue;
		if (floatabs(hit[2] - g_Sign[i][S_Z]) > half * 0.25 + 8.0) continue;

		// czy nic nie zaslania
		new Float:frac;
		new Float:from[3];
		for (new a = 0; a < 3; a++)
		{
			from[a] = eye[a] + g_Shift[a];
			hit[a] = from[a] + dir[a] * (t - 4.0);
		}
		engfunc(EngFunc_TraceLine, from, hit, IGNORE_MONSTERS, id, 0);
		get_tr2(0, TR_flFraction, frac);
		if (frac >= 1.0) return i;
	}
	return -1;
}

show_leader(id, zone)
{
	new txt[160], name[32], last;
	new kills = klasyk_get_zone_leader(zone, name, charsmax(name), last);

	if (g_NoLeader)
		formatex(txt, charsmax(txt), "%s^nStrefa: %s", g_ZoneTitle[zone], g_ZoneName[zone]);
	else if (kills > 0)
		formatex(txt, charsmax(txt), "%s: %s^nFragi w strefie: %d (%s)^n/strefy", g_ZoneTitle[zone], name, kills, last ? "zeszły tydzień" : "ten tydzień");
	else
		formatex(txt, charsmax(txt), "%s: tytuł wolny^nZdobywaj fragi w strefie %s^n/strefy", g_ZoneTitle[zone], g_ZoneName[zone]);

	set_hudmessage(230, 190, 90, -1.0, 0.65, 0, 0.0, 0.7, 0.0, 0.1, -1);
	ShowSyncHudMsg(id, g_HudSync, "%s", txt);
}
