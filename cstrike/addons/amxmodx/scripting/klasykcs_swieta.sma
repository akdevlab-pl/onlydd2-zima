/*
 * KlasykCS.pl - Swieta: lampki, choinki i balwany na de_dust2 oraz prezenty po fragu
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Ozdoby: lampki na scianach, choinki i balwany na skrzyniach, dachach i w rogach.
 * Te w rogach na ziemi sa twarde jak skrzynia, zeby nikt nie chowal sie w srodku.
 * Miejsca wybrane z danych mapy. Mapa .bsp nie jest zmieniana.
 *
 * Prezenty (domyslnie wylaczone, klasyk_prezenty 1): po fragu moze wypasc paczka, ktora podnosi kazdy. W srodku sa tylko
 * zyczenia albo swiateczny tytul na czacie do konca mapy. Zadnej broni i zycia.
 *
 * Dziala samo od 1 grudnia do 6 stycznia (klasyk_swieta 1).
 * Komenda: /prezenty
 *
 * Wymaga: AMX Mod X 1.10, moduly: cstrike, fakemeta, hamsandwich
 */

#include <amxmodx>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "KlasykCS Swieta"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

#define MDL_LAMPKI  "models/klasykcs/lampki.mdl"
#define MDL_PREZENT "models/klasykcs/prezent.mdl"
#define SND_PREZENT "items/gunpickup2.wav"

#define COLORS    4        // ile skorek maja lampki
#define GIFT_LIFE 25.0
#define GIFT_MAX  10

new const g_GiftClass[] = "klasyk_prezent";

// x, y, z, normalna sciany (wspolrzedne de_dust2)
new const Float:g_Lamp[][5] = {
	{ -1984.0, 640.0, 288.0, 0.0, -1.0 },   // Tunele
	{ -1216.0, 1376.0, 16.0, 1.0, 0.0 },   // Tunele
	{ -2048.0, 256.0, 160.0, 1.0, 0.0 },   // Tunele
	{ -1952.0, 1152.0, 176.0, 0.0, 1.0 },   // Tunele
	{ 1600.0, 2688.0, 256.0, -1.0, 0.0 },   // Bombsite A
	{ 608.0, 2720.0, 256.0, 0.0, -1.0 },   // Bombsite A
	{ 256.0, 2080.0, 256.0, 1.0, 0.0 },   // Short
	{ 896.0, 1216.0, 224.0, 0.0, -1.0 },   // Long
	{ 1792.0, 896.0, 224.0, -1.0, 0.0 },   // Long
	{ 640.0, -384.0, 192.0, 0.0, 1.0 },   // Long
	{ -256.0, 2368.0, 48.0, -1.0, 0.0 },   // CT Spawn
	{ -1280.0, 2144.0, 208.0, 1.0, 0.0 },   // CT Spawn
	{ -512.0, 1408.0, 80.0, 1.0, 0.0 },   // Mid
	{ -160.0, 288.0, 160.0, 0.0, 1.0 },   // Mid
	{ -2112.0, 2432.0, 224.0, 1.0, 0.0 },   // Bombsite B
	{ -1344.0, 2464.0, 208.0, -1.0, 0.0 },   // Bombsite B
	{ -1664.0, 2880.0, 208.0, 0.0, -1.0 },   // Bombsite B
	{ 256.0, -896.0, 160.0, 0.0, 1.0 },   // T Spawn
	{ -960.0, -448.0, 288.0, -1.0, 0.0 },   // T Spawn
	{ -2048.0, -1024.0, 304.0, 0.0, 1.0 },   // T Spawn
	{ 384.0, -544.0, 160.0, -1.0, 0.0 }    // T Spawn
};

enum { D_MALA = 0, D_DUZA, D_SNIEG, D_BALWAN, D_TYPES };
new const g_DecModel[D_TYPES][] = {
	"models/klasykcs/choinka_mala.mdl", "models/klasykcs/choinka_duza.mdl",
	"models/klasykcs/choinka_snieg.mdl", "models/klasykcs/balwan.mdl"
};
// promien i wysokosc pudelka: widocznosc oraz to, co jest twarde w rogach
new const Float:g_DecBox[D_TYPES][2]   = { { 50.0, 101.0 }, { 88.0, 180.0 }, { 88.0, 175.0 }, { 30.0, 75.0 } };
new const Float:g_DecSolid[D_TYPES][2] = { { 26.0, 101.0 }, { 40.0, 180.0 }, { 40.0, 175.0 }, { 17.0, 75.0 } };
new const Float:g_DecLift[D_TYPES]     = { 0.0, 0.0, 44.0, 3.0 };   // o ile podstawa modelu jest pod jego srodkiem

// typ (0 mala, 1 duza, 2 osniezona, 3 balwan), x, y, z podstawy, obrot, 1 = twarde (stoi na ziemi)
new const Float:g_Dec[][6] = {
	{ 1.0, -928.0, -640.0, 352.0, 180.0, 0.0 },   // T Spawn
	{ 2.0, -1056.0, -1120.0, 352.0, 90.0, 0.0 },   // T Spawn
	{ 1.0, -1696.0, -160.0, 256.0, 270.0, 0.0 },   // T Spawn
	{ 2.0, -2080.0, -1088.0, 352.0, 90.0, 0.0 },   // T Spawn
	{ 2.0, 384.0, -352.0, 192.0, 180.0, 0.0 },   // T Spawn
	{ 1.0, 288.0, -800.0, 0.0, 135.0, 1.0 },   // T Spawn
	{ 3.0, -1056.0, -416.0, 128.0, 225.0, 1.0 },   // T Spawn
	{ 0.0, 832.0, 1120.0, 128.0, 0.0, 0.0 },   // Long
	{ 0.0, 1024.0, 320.0, 96.0, 90.0, 0.0 },   // Long
	{ 0.0, 1728.0, 384.0, 256.0, 180.0, 0.0 },   // Long
	{ 0.0, 1728.0, 1856.0, 136.0, 180.0, 0.0 },   // Long
	{ 3.0, 928.0, 1184.0, 64.0, 270.0, 0.0 },   // Long
	{ 3.0, 992.0, 160.0, 192.0, 90.0, 0.0 },   // Long
	{ 2.0, -96.0, 1632.0, 256.0, 0.0, 0.0 },   // Short
	{ 0.0, 32.0, 1568.0, 128.0, 180.0, 0.0 },   // Short
	{ 0.0, -544.0, 608.0, 128.0, 0.0, 0.0 },   // Mid
	{ 0.0, -544.0, 160.0, 128.0, 90.0, 0.0 },   // Mid
	{ 3.0, -320.0, 288.0, 64.0, 90.0, 0.0 },   // Mid
	{ 0.0, -1984.0, 576.0, 128.0, 270.0, 0.0 },   // Tunele
	{ 2.0, -2176.0, 3040.0, 256.0, 0.0, 0.0 },   // Bombsite B
	{ 1.0, -1856.0, 3040.0, 256.0, 270.0, 0.0 },   // Bombsite B
	{ 2.0, -2176.0, 2272.0, 256.0, 0.0, 0.0 },   // Bombsite B
	{ 0.0, -2080.0, 3136.0, 160.0, 270.0, 0.0 },   // Bombsite B
	{ 0.0, -1824.0, 1824.0, 128.0, 90.0, 0.0 },   // Bombsite B
	{ 3.0, -1632.0, 2784.0, 0.0, 225.0, 1.0 },   // Bombsite B
	{ 0.0, 1504.0, 2944.0, 128.0, 225.0, 1.0 },   // Bombsite A
	{ 1.0, -1312.0, 2624.0, 256.0, 0.0, 0.0 },   // CT Spawn
	{ 0.0, -1184.0, 2080.0, 48.0, 0.0, 0.0 },   // CT Spawn
	{ 1.0, -352.0, 1760.0, -128.0, 45.0, 1.0 },   // CT Spawn
	{ 3.0, -704.0, 2560.0, -96.0, 315.0, 1.0 }   // CT Spawn
};

new const g_Wish[][] = {
	"Wesołych Świąt i samych headshotów!",
	"Oby Twój ping był niski, a karp duży.",
	"Dużo zdrowia, mało flashy w oczy.",
	"W Nowym Roku samych wygranych clutchy!",
	"Niech barszcz będzie gorący, a lufa zimna.",
	"Spokojnych Świąt, bez teściowej na B.",
	"Pod choinkę: AWP. W prawdziwym życiu: skarpety.",
	"Żeby Ci w Wigilię nikt nie campił przy pierogach.",
	"Szczęśliwego Nowego Roku i udanych rushy!",
	"Rózga! Za kampienie na Longu."
};

// tytuly na czacie, ostatni jest rzadki
new const g_Title[][] = { "Elf", "Renifer", "Śnieżynka", "Bałwan", "Pan Karp", "Pierożek", "Kolędnik", "Święty Mikołaj" };

new g_Lamps[sizeof g_Lamp], g_Decs[sizeof g_Dec];
new Float:g_Shift[3];
new bool:g_Season, bool:g_Decor, bool:g_GiftOk;
new g_Skin, g_MaxPlayers, g_InfoTarget;
new g_MyTitle[33], g_Count[33];    // tytul: numer + 1, 0 = brak

new cvOn, cvDecor, cvGifts, cvChance;

public plugin_natives()
{
	register_library("klasykcs_swieta");
	register_native("klasyk_get_xmas_title", "native_get_xmas_title");
}

// klasyk_get_xmas_title(id, output[], len) - 1, gdy gracz ma swiateczny tytul
public native_get_xmas_title(plugin, params)
{
	new id = get_param(1);
	if (id < 1 || id > 32 || !g_MyTitle[id]) return 0;
	set_string(2, g_Title[g_MyTitle[id] - 1], get_param(3));
	return 1;
}

public plugin_precache()
{
	new month, day;
	date(_, month, day);
	g_Season = month == 12 || (month == 1 && day <= 6);
	if (!g_Season) return;

	// precache_model bez pliku wywraca serwer, dlatego najpierw sprawdzamy
	g_GiftOk = try_model(MDL_PREZENT);
	if (g_GiftOk) precache_sound(SND_PREZENT);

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

	g_Decor = try_model(MDL_LAMPKI);
	for (new i = 0; i < D_TYPES; i++)
		if (!try_model(g_DecModel[i])) g_Decor = false;
}

bool:try_model(const file[])
{
	if (!file_exists(file, true))
	{
		log_amx("Brak pliku %s.", file);
		return false;
	}
	precache_model(file);
	return true;
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvOn     = register_cvar("klasyk_swieta", "1");
	cvDecor  = register_cvar("klasyk_ozdoby", "1");
	cvGifts  = register_cvar("klasyk_prezenty", "0");
	cvChance = register_cvar("klasyk_prezenty_szansa", "40");

	register_clcmd("say /prezenty", "cmd_Gifts");
	register_clcmd("say_team /prezenty", "cmd_Gifts");

	g_MaxPlayers = get_maxplayers();
	g_InfoTarget = engfunc(EngFunc_AllocString, "info_target");
	if (!g_GiftOk) return;

	register_event("DeathMsg", "ev_DeathMsg", "a");
	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0");
	RegisterHam(Ham_Touch, "info_target", "fw_Touch", 0);
	set_task(1.0, "task_Expire", .flags = "b");
}

// po wczytaniu amxx.cfg, zeby cvary mialy juz swoje wartosci
public plugin_cfg()
{
	if (!g_Decor) return;

	new Float:org[3], Float:mins[3], Float:maxs[3];
	for (new i = 0; i < sizeof g_Lamp; i++)
	{
		for (new a = 0; a < 3; a++) org[a] = g_Lamp[i][a];
		org[0] += g_Lamp[i][3];
		org[1] += g_Lamp[i][4];
		maxs[0] = floatabs(g_Lamp[i][4]) * 96.0 + 3.0;
		maxs[1] = floatabs(g_Lamp[i][3]) * 96.0 + 3.0;
		maxs[2] = 2.0;
		mins[0] = -maxs[0];
		mins[1] = -maxs[1];
		mins[2] = -18.0;
		g_Lamps[i] = make_decor(MDL_LAMPKI, org, floatatan2(g_Lamp[i][4], g_Lamp[i][3], degrees), mins, maxs);
	}
	for (new i = 0; i < sizeof g_Dec; i++)
	{
		new t = floatround(g_Dec[i][0]), bool:hard = g_Dec[i][5] > 0.0;
		new Float:r = hard ? g_DecSolid[t][0] : g_DecBox[t][0];
		for (new a = 0; a < 3; a++) org[a] = g_Dec[i][a + 1];
		org[2] += g_DecLift[t];
		mins[0] = mins[1] = -r;
		maxs[0] = maxs[1] = r;
		mins[2] = -g_DecLift[t];
		maxs[2] = (hard ? g_DecSolid[t][1] : g_DecBox[t][1]) - g_DecLift[t];
		g_Decs[i] = make_decor(g_DecModel[t], org, g_Dec[i][4], mins, maxs, hard);
	}
	set_task(1.0, "task_Blink", .flags = "b");
}

make_decor(const model[], const Float:pos[3], Float:yaw, const Float:mins[3], const Float:maxs[3], bool:hard = false)
{
	new ent = engfunc(EngFunc_CreateNamedEntity, g_InfoTarget);
	if (!pev_valid(ent)) return 0;

	set_pev(ent, pev_classname, "klasyk_ozdoba");
	engfunc(EngFunc_SetModel, ent, model);
	set_pev(ent, pev_solid, hard ? SOLID_BBOX : SOLID_NOT);
	set_pev(ent, pev_movetype, MOVETYPE_NONE);

	new Float:ang[3], Float:org[3];
	ang[1] = yaw;
	set_pev(ent, pev_angles, ang);
	// pelny rozmiar: serwer wysyla ozdobe, gdy widac dowolny jej kawalek
	engfunc(EngFunc_SetSize, ent, mins, maxs);
	for (new a = 0; a < 3; a++) org[a] = pos[a] + g_Shift[a];
	engfunc(EngFunc_SetOrigin, ent, org);
	return ent;
}

// kolory wedruja po zarowkach; tu tez dziala wlaczanie i wylaczanie ozdob
public task_Blink()
{
	new bool:on = get_pcvar_num(cvOn) && get_pcvar_num(cvDecor);
	g_Skin = (g_Skin + 1) % COLORS;
	for (new i = 0; i < sizeof g_Lamps; i++) update_decor(g_Lamps[i], on, g_Skin);
	for (new i = 0; i < sizeof g_Decs; i++)
	{
		update_decor(g_Decs[i], on, 0);
		if (g_Dec[i][5] > 0.0 && g_Decs[i] && pev_valid(g_Decs[i])) set_pev(g_Decs[i], pev_solid, on ? SOLID_BBOX : SOLID_NOT);
	}
}

update_decor(ent, bool:on, skin)
{
	if (!ent || !pev_valid(ent)) return;
	new eff = pev(ent, pev_effects);
	set_pev(ent, pev_effects, on ? (eff & ~EF_NODRAW) : (eff | EF_NODRAW));
	if (on) set_pev(ent, pev_skin, skin);
}

/* ---------------- Prezenty ---------------- */

public client_putinserver(id)   g_MyTitle[id] = g_Count[id] = 0;
public client_disconnected(id)  g_MyTitle[id] = g_Count[id] = 0;

public ev_DeathMsg()
{
	new killer = read_data(1), victim = read_data(2);
	if (!get_pcvar_num(cvOn) || !get_pcvar_num(cvGifts)) return;
	if (killer < 1 || killer > g_MaxPlayers || killer == victim || !is_user_connected(killer) || is_user_bot(killer)) return;
	if (!is_user_connected(victim) || cs_get_user_team(killer) == cs_get_user_team(victim)) return;
	if (random_num(1, 100) > get_pcvar_num(cvChance)) return;

	new n, ent = -1;
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", g_GiftClass)) > 0) n++;
	if (n >= GIFT_MAX) return;

	new Float:o[3];
	pev(victim, pev_origin, o);
	drop_gift(o);
}

drop_gift(const Float:o[3])
{
	new ent = engfunc(EngFunc_CreateNamedEntity, g_InfoTarget);
	if (!pev_valid(ent)) return;

	set_pev(ent, pev_classname, g_GiftClass);
	engfunc(EngFunc_SetModel, ent, MDL_PREZENT);
	engfunc(EngFunc_SetSize, ent, Float:{ -8.0, -8.0, 0.0 }, Float:{ 8.0, 8.0, 16.0 });
	set_pev(ent, pev_solid, SOLID_TRIGGER);
	set_pev(ent, pev_movetype, MOVETYPE_TOSS);
	set_pev(ent, pev_skin, random(3));
	set_pev(ent, pev_sequence, 0);
	set_pev(ent, pev_animtime, get_gametime());
	set_pev(ent, pev_framerate, 1.0);
	set_pev(ent, pev_fuser1, get_gametime() + GIFT_LIFE);
	engfunc(EngFunc_SetOrigin, ent, o);
}

public fw_Touch(ent, id)
{
	if (id < 1 || id > g_MaxPlayers || !pev_valid(ent)) return HAM_IGNORED;

	new cls[20];
	pev(ent, pev_classname, cls, charsmax(cls));
	if (!equal(cls, g_GiftClass)) return HAM_IGNORED;
	if (!is_user_alive(id) || is_user_bot(id) || pev(ent, pev_flags) & FL_KILLME) return HAM_IGNORED;

	kill_gift(ent);
	open_gift(id);
	return HAM_IGNORED;
}

open_gift(id)
{
	g_Count[id]++;
	emit_sound(id, CHAN_ITEM, SND_PREZENT, 0.7, ATTN_NORM, 0, PITCH_HIGH);

	if (random_num(1, 100) <= 60)
	{
		client_print_color(id, print_team_default, "%s Prezent: ^4%s", TAG, g_Wish[random(sizeof g_Wish)]);
		return;
	}

	new rare = sizeof g_Title - 1;
	new t = random_num(1, 100) <= 8 ? rare : random(rare);
	g_MyTitle[id] = t + 1;
	client_print_color(id, print_team_default, "%s Prezent: tytuł ^4%s^1 na czacie do końca mapy!", TAG, g_Title[t]);

	if (t == rare)
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		client_print_color(0, id, "%s ^3%s^1 rozpakowuje rzadki prezent i zostaje ^4%s^1!", TAG, name, g_Title[t]);
	}
}

kill_gift(ent) set_pev(ent, pev_flags, pev(ent, pev_flags) | FL_KILLME);

public ev_NewRound()   clear_gifts(0.0);
public task_Expire()   clear_gifts(get_gametime());

// now = 0: usuwa wszystkie, inaczej tylko te po terminie
clear_gifts(Float:now)
{
	new ent = -1, Float:end;
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", g_GiftClass)) > 0)
	{
		pev(ent, pev_fuser1, end);
		if (now == 0.0 || now >= end) kill_gift(ent);
	}
}

public cmd_Gifts(id)
{
	if (!g_GiftOk || !get_pcvar_num(cvOn) || !get_pcvar_num(cvGifts))
	{
		client_print_color(id, print_team_default, "%s Prezenty są teraz wyłączone.", TAG);
		return PLUGIN_CONTINUE;
	}
	new title[32];
	if (g_MyTitle[id]) copy(title, charsmax(title), g_Title[g_MyTitle[id] - 1]);
	client_print_color(id, print_team_default, "%s Twoje prezenty na tej mapie: ^4%d^1. Tytuł: ^4%s^1.", TAG, g_Count[id], title[0] ? title : "brak");
	client_print_color(id, print_team_default, "%s Prezent czasem wypada po fragu, podnosi go każdy. W środku życzenia albo tytuł na czacie, bez broni i życia.", TAG);
	return PLUGIN_CONTINUE;
}
