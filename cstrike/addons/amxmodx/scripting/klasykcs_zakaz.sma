/*
 * KlasykCS.pl - zamkniete B i tunele, gdy gra za malo osob
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Na poczatku rundy wtyczka liczy graczy w druzynach (razem z botami). Gdy jest ich
 * mniej niz klasyk_b_min_graczy, zamyka 4 wejscia: tunele od strony T, tunele z mida,
 * drzwi na B i okno na B. Kazda granica to widoczna krata z tabliczka z obu stron.
 * Zatrzymuje graczy, bron, bombe, granaty i kule. Stan nie zmienia sie w trakcie rundy.
 *
 * Mapa .bsp nie jest zmieniana. Dziala na de_dust2 i de_dust2_snow.
 * Boty (YaPB) nie znaja granic, dlatego potrzebuja plikow sciezek bez B i tuneli:
 * zakaz-wejscia/boty/ i README.md.
 *
 * Plik: sprites/klasykcs/klasyk_zakaz.spr (bez niego wtyczka nic nie robi)
 * Cvar: klasyk_b_min_graczy 5 (0 = B zawsze otwarte), dziala od nastepnej rundy
 *
 * Wymaga: AMX Mod X 1.10, moduly: cstrike, engine, fakemeta
 */

#include <amxmodx>
#include <cstrike>
#include <engine>
#include <fakemeta>

#define PLUGIN  "KlasykCS Zakaz wejscia"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

#define SPR_ZAKAZ "sprites/klasykcs/klasyk_zakaz.spr"
#define SPR_SIZE  256.0
#define CLASS     "klasyk_zakaz"

#define HALF_THICK 4.0      // polowa grubosci granicy
#define SIDE       2.0      // odstep tabliczki od srodka granicy
#define TOUCH_GAP  2.0      // co ile sekund przypominac graczowi, ktory napiera na granice

#define TASK_NOTICE 7300

enum _:GATE
{
	G_AXIS,                 // 0 = granica w poprzek osi x, 1 = w poprzek osi y
	Float:G_POS,            // polozenie na tej osi
	Float:G_U1, Float:G_U2, // zakres na drugiej osi
	Float:G_Z1, Float:G_Z2,
	Float:G_SIZE            // bok kwadratowej grafiki, brzegi chowaja sie w scianach
};

// wspolrzedne de_dust2, troche wieksze niz same otwory
new const g_Gate[][GATE] = {
	{ 1,   708.0, -1730.0, -1598.0,   28.0, 186.0, 152.0 },   // tunele od strony T
	{ 0,  -538.0,  1334.0,  1490.0, -132.0,  10.0, 152.0 },   // tunele z mida
	{ 0, -1269.5,  2082.0,  2274.0,  -12.0, 168.0, 176.0 },   // drzwi na B
	{ 0, -1300.0,  2600.0,  2720.0,  138.0, 226.0, 116.0 }    // okno na B
};

new g_Ent[sizeof g_Gate][2];    // [0] zatrzymuje i ma grafike z przodu, [1] sama grafika z tylu
new Float:g_Shift[3];           // przesuniecie mapy wzgledem de_dust2
new bool:g_Ready, bool:g_Closed;
new Float:g_NextTouch[33];
new g_MaxPlayers, g_HudSync;
new cvMin;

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
	if (!file_exists(SPR_ZAKAZ))
	{
		log_amx("Brak pliku %s - B i tunele zostaja otwarte.", SPR_ZAKAZ);
		return;
	}

	precache_model(SPR_ZAKAZ);
	g_Ready = true;
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvMin = register_cvar("klasyk_b_min_graczy", "5");
	if (!g_Ready) return;

	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0");
	register_touch(CLASS, "player", "fw_Touch");

	g_MaxPlayers = get_maxplayers();
	g_HudSync = CreateHudSyncObj();
}

// po wczytaniu amxx.cfg, zeby cvar mial juz swoja wartosc
public plugin_cfg()
{
	if (!g_Ready) return;

	for (new i = 0; i < sizeof g_Gate; i++)
	{
		g_Ent[i][0] = make_side(i, SIDE);
		g_Ent[i][1] = make_side(i, -SIDE);
	}
	g_Closed = should_close();
	apply_state();
}

public client_putinserver(id)
{
	g_NextTouch[id] = 0.0;
}

/* ---------------- Granice ---------------- */

make_side(i, Float:side)
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
	if (!pev_valid(ent)) return 0;

	set_pev(ent, pev_classname, CLASS);
	engfunc(EngFunc_SetModel, ent, SPR_ZAKAZ);
	set_pev(ent, pev_solid, SOLID_NOT);
	set_pev(ent, pev_movetype, MOVETYPE_NONE);
	set_pev(ent, pev_takedamage, DAMAGE_NO);
	set_pev(ent, pev_scale, g_Gate[i][G_SIZE] / SPR_SIZE);
	set_pev(ent, pev_framerate, 0.0);
	set_pev(ent, pev_rendermode, kRenderTransAlpha);
	set_pev(ent, pev_renderamt, 255.0);
	set_pev(ent, pev_rendercolor, Float:{ 255.0, 255.0, 255.0 });

	new axis = g_Gate[i][G_AXIS], other = 1 - axis;

	// sprite "oriented" patrzy w glab granicy, inaczej napis bylby lustrzany
	new Float:ang[3];
	ang[1] = axis ? (side > 0.0 ? -90.0 : 90.0) : (side > 0.0 ? 180.0 : 0.0);
	set_pev(ent, pev_angles, ang);

	new Float:org[3];
	org[axis]  = g_Gate[i][G_POS] + side;
	org[other] = (g_Gate[i][G_U1] + g_Gate[i][G_U2]) * 0.5;
	org[2]     = (g_Gate[i][G_Z1] + g_Gate[i][G_Z2]) * 0.5;

	// obie strony maja ten sam obrys: cala granica
	new Float:mins[3], Float:maxs[3];
	mins[axis]  = -HALF_THICK - side;
	maxs[axis]  = HALF_THICK - side;
	mins[other] = g_Gate[i][G_U1] - org[other];
	maxs[other] = g_Gate[i][G_U2] - org[other];
	mins[2]     = g_Gate[i][G_Z1] - org[2];
	maxs[2]     = g_Gate[i][G_Z2] - org[2];
	engfunc(EngFunc_SetSize, ent, mins, maxs);

	for (new a = 0; a < 3; a++) org[a] += g_Shift[a];
	engfunc(EngFunc_SetOrigin, ent, org);
	return ent;
}

apply_state()
{
	for (new i = 0; i < sizeof g_Gate; i++)
	{
		for (new s = 0; s < 2; s++)
		{
			new ent = g_Ent[i][s];
			if (!pev_valid(ent)) continue;

			new eff = pev(ent, pev_effects);
			set_pev(ent, pev_effects, g_Closed ? (eff & ~EF_NODRAW) : (eff | EF_NODRAW));
			if (s == 0) set_pev(ent, pev_solid, g_Closed ? SOLID_BBOX : SOLID_NOT);

			// ponowne podpiecie do swiata, dopiero wtedy silnik widzi zmiane pev_solid
			new Float:org[3];
			pev(ent, pev_origin, org);
			engfunc(EngFunc_SetOrigin, ent, org);
		}
	}
}

/* ---------------- Stan na runde ---------------- */

// Gracz, ktory wchodzi, zastepuje bota, ale YaPB wyrzuca bota chwile pozniej. Przez ten
// moment jest o jedna osobe za duzo, dlatego botow liczymy najwyzej do yb_quota.
count_players()
{
	new humans, bots;
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_connected(id) || is_user_hltv(id)) continue;
		new CsTeams:team = cs_get_user_team(id);
		if (team != CS_TEAM_T && team != CS_TEAM_CT) continue;
		if (is_user_bot(id)) bots++;
		else humans++;
	}

	new mode[8];
	get_cvar_string("yb_quota_mode", mode, charsmax(mode));
	if (equal(mode, "fill")) bots = min(bots, max(get_cvar_num("yb_quota") - humans, 0));
	return humans + bots;
}

bool:should_close()
{
	return count_players() < get_pcvar_num(cvMin);
}

// wszyscy zaraz odradzaja sie na spawnach, wiec nikt nie zostaje za granica
public ev_NewRound()
{
	new bool:was = g_Closed;
	g_Closed = should_close();
	if (g_Closed != was)
	{
		apply_state();
		if (g_Closed)
			client_print_color(0, print_team_default, "%s ^3B i tunele zamknięte^1, bo gra mniej niż ^4%d^1 osób. Gramy na A.", TAG, get_pcvar_num(cvMin));
		else
			client_print_color(0, print_team_default, "%s ^4B i tunele otwarte!^1 Gramy na obu bombsite'ach.", TAG);
	}

	remove_task(TASK_NOTICE);
	if (g_Closed) set_task(1.0, "task_Notice", TASK_NOTICE);
}

public task_Notice()
{
	set_hudmessage(230, 190, 90, -1.0, 0.24, 0, 0.0, 5.0, 0.2, 0.5, -1);
	ShowSyncHudMsg(0, g_HudSync, "B I TUNELE ZAMKNIĘTE^nOtwarte od %d graczy. Gramy na A!", get_pcvar_num(cvMin));
}

public fw_Touch(ent, id)
{
	if (!g_Closed || !is_user_alive(id) || is_user_bot(id)) return;

	new Float:now = get_gametime();
	if (now < g_NextTouch[id]) return;
	g_NextTouch[id] = now + TOUCH_GAP;
	client_print(id, print_center, "Zamknięte. Otwarte od %d graczy", get_pcvar_num(cvMin));
}
