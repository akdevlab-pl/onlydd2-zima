/*
 *  Xmas Decor  1.0.0
 *  Autor: AK-DeVLab
 *  Strona: AK-DevLab.pl
 *
 *  OPIS
 *    Admin stawia swiateczne ozdoby prosto w grze: wybiera z listy, celuje, widzi podglad
 *    (tylko on) i stawia klawiszem 1. Dziala tez z widza, w swobodnym locie.
 *    Uklad kazdej mapy zapisuje sie sam po kazdej zmianie i wraca po zmianie mapy:
 *    addons/amxmodx/data/xmas_decor/<mapa>.txt
 *    Ozdoby nie blokuja ruchu ani strzalow. Gdy ktos stanie w srodku, ozdoba robi sie
 *    przezroczysta, zeby nie byla kryjowka.
 *
 *  WYMAGANIA
 *    AMX Mod X 1.10, modul fakemeta
 *
 *  KOMENDY (flaga l, ADMIN_RCON, do zmiany w linii #define ACCESS)
 *    say /ozdoby, amx_ozdoby
 *
 *  CVARY
 *    xmas_decor 1      0 = chowa wszystkie ozdoby, uklad zostaje
 *
 *  SEZON
 *    Ozdoby dzialaja od 1 grudnia do 6 stycznia. Caly rok: #define SEASON 0
 *
 *  INSTALACJA
 *    1. xmas_decor.amxx do addons/amxmodx/plugins/, wpis w plugins.ini
 *    2. folder models/xmas_decor do cstrike/models/ (na FastDL tez)
 *
 *  LICENCJA
 *    GNU GPL v2 lub nowsza: kod, 13 modeli ozdob i lampki.
 *    Modele 4 choinek i balwana: stare paczki z gamebanana.com, nie nasze.
 */

#include <amxmodx>
#include <amxmisc>
#include <fakemeta>

#define PLUGIN  "Xmas Decor"
#define VERSION "1.0.0"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[Ozdoby]^1"
#define SEASON 1          // 1 = tylko od 1 grudnia do 6 stycznia, 0 = caly rok
#define ACCESS ADMIN_RCON

#define MAX_ITEMS  40
#define REACH      2000.0
#define TURN       15.0
#define LIFT_STEP  4.0
#define COLORS     4        // ile skorek maja migajace lampki

#define TASK_GHOST 7301

new const DIR[] = "models/xmas_decor/";
new const CLASS[] = "xmas_decor";
new const MENU_NAME[] = "XmasDecor";

enum _:Kind
{
	K_Key[16],          // nazwa w pliku, nie zmieniac
	K_Name[32],
	K_Model[24],
	K_Lights[16],       // osobny model lampek, "" = brak
	bool:K_Wall,        // wisi na scianie
	bool:K_Blink,       // skorki to migajace lampki, nie kolory do wyboru
	K_Skins,
	Float:K_R,          // promien
	Float:K_Lo,         // dol i gora wzgledem punktu postawienia
	Float:K_Hi,
	Float:K_Lift        // o ile srodek modelu jest nad podstawa
};

new const g_Kind[][Kind] = {
	{ "choinka_mala",   "Choinka mała",        "choinka_mini",  "lampki_mini",  false, false, 1, 30.0,   0.0,  61.0,  1.0 },
	{ "choinka_srednia","Choinka średnia",     "choinka_mala",  "lampki_mala",  false, false, 1, 50.0,   0.0, 101.0,  0.0 },
	{ "choinka_duza",   "Choinka duża",        "choinka_duza",  "lampki_duza",  false, false, 1, 88.0,   0.0, 180.0,  0.0 },
	{ "choinka_snieg",  "Choinka ośnieżona",   "choinka_snieg", "lampki_snieg", false, false, 1, 88.0,   0.0, 175.0, 44.0 },
	{ "balwan",         "Bałwanek",            "balwan",        "",             false, false, 1, 30.0,   0.0,  79.0,  3.0 },
	{ "prezent",        "Prezent",             "prezent",    "",             false, false, 4, 26.0,   0.0,  40.0,  0.0 },
	{ "prezenty",       "Stos prezentów",      "prezenty",   "",             false, false, 4, 34.0,   0.0,  46.0,  0.0 },
	{ "mikolaj",        "Święty Mikołaj",      "mikolaj",    "",             false, false, 1, 24.0,   0.0,  70.0,  0.0 },
	{ "renifer",        "Renifer",             "renifer",    "",             false, false, 1, 34.0,   0.0,  81.0,  0.0 },
	{ "sanie",          "Sanie z prezentami",  "sanie",      "",             false, false, 1, 41.0,   0.0,  50.0,  0.0 },
	{ "piernik",        "Piernikowy ludzik",   "piernik",    "",             false, false, 1, 21.0,   0.0,  45.0,  0.0 },
	{ "laska",          "Laska cukrowa",       "laska",      "",             false, false, 2, 22.0,   0.0,  71.0,  0.0 },
	{ "bombka",         "Wielka bombka",       "bombka",     "",             false, false, 4, 18.0,   0.0,  44.0,  0.0 },
	{ "latarnia",       "Latarnia ze świecą",  "latarnia",   "",             false, false, 1, 27.0,   0.0,  45.0,  0.0 },
	{ "wieniec",        "Wieniec (ściana)",    "wieniec",    "",             true,  true,  1, 25.0, -33.0,  25.0,  0.0 },
	{ "gwiazda",        "Świecąca gwiazda (ściana)", "gwiazda", "",          true,  false, 1, 46.0, -46.0,  46.0,  0.0 },
	{ "skarpeta",       "Skarpeta (ściana)",   "skarpeta",   "",             true,  false, 2, 19.0, -39.0,  10.0,  0.0 },
	{ "lampki",         "Sznur lampek (ściana)", "lampki",      "",             true,  true,  1, 103.0, -28.0,  8.0,  0.0 }
};

enum _:Item { I_Kind, I_Ent, I_Lights, I_Skin, Float:I_X, Float:I_Y, Float:I_Z, Float:I_Yaw, bool:I_Clear };

new g_Item[MAX_ITEMS][Item], g_Num;
new bool:g_Ok[sizeof g_Kind], bool:g_OkLights[sizeof g_Kind];
new bool:g_Season, g_InfoTarget, g_Blink, g_File[128];

// edytor: jeden admin naraz
new g_Ed, g_Sel, g_Skin, g_Moving = -1, g_Aimed = -1;
new Float:g_Rot, Float:g_Up, Float:g_Pos[3], Float:g_Yaw, bool:g_CanPlace;
new g_Ghost, g_GhostLights, g_Pack, g_MenuId, g_LastText[512];

new cvOn;

public plugin_precache()
{
	new month, day;
	date(_, month, day);
	g_Season = !SEASON || month == 12 || (month == 1 && day <= 6);
	if (!g_Season) return;

	// precache_model bez pliku wywraca serwer, dlatego najpierw sprawdzamy
	new file[64];
	for (new i = 0; i < sizeof g_Kind; i++)
	{
		model_path(g_Kind[i][K_Model], file, charsmax(file));
		g_Ok[i] = bool:file_exists(file, true);
		if (!g_Ok[i])
		{
			log_amx("Brak pliku %s, ozdoba niedostepna.", file);
			continue;
		}
		precache_model(file);
		if (!g_Kind[i][K_Lights][0]) continue;
		model_path(g_Kind[i][K_Lights], file, charsmax(file));
		g_OkLights[i] = bool:file_exists(file, true);
		if (g_OkLights[i]) precache_model(file);
	}
}

model_path(const name[], out[], len) formatex(out, len, "%s%s.mdl", DIR, name);

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvOn = register_cvar("xmas_decor", "1");

	register_clcmd("amx_ozdoby", "cmd_Open", ACCESS, "- stawianie swiatecznych ozdob na mapie");
	register_clcmd("say /ozdoby", "cmd_Open", ACCESS);
	register_clcmd("say_team /ozdoby", "cmd_Open", ACCESS);

	g_MenuId = register_menuid(MENU_NAME);
	register_menucmd(g_MenuId, 1023, "mh_Edit");
	g_InfoTarget = engfunc(EngFunc_AllocString, "info_target");
}

public plugin_cfg()
{
	if (!g_Season) return;

	new map[32];
	get_localinfo("amxx_datadir", g_File, charsmax(g_File));
	add(g_File, charsmax(g_File), "/xmas_decor");
	if (!dir_exists(g_File)) mkdir(g_File);
	get_mapname(map, charsmax(map));
	strtolower(map);
	add(g_File, charsmax(g_File), "/");
	add(g_File, charsmax(g_File), map);
	add(g_File, charsmax(g_File), ".txt");

	load_items();
	set_task(1.0, "task_Blink", .flags = "b");
	set_task(0.3, "task_Clear", .flags = "b");
}

/* ---------------- Zapis ---------------- */

load_items()
{
	new f = fopen(g_File, "rt");
	if (!f) return;

	new line[128], key[16], x[16], y[16], z[16], yaw[16], skin[8];
	while (g_Num < MAX_ITEMS && fgets(f, line, charsmax(line)))
	{
		trim(line);
		if (!line[0] || line[0] == ';') continue;
		if (parse(line, key, charsmax(key), x, charsmax(x), y, charsmax(y), z, charsmax(z), yaw, charsmax(yaw), skin, charsmax(skin)) < 6) continue;
		new k = find_kind(key);
		if (k < 0) continue;
		new Float:pos[3];
		pos[0] = str_to_float(x);
		pos[1] = str_to_float(y);
		pos[2] = str_to_float(z);
		// ozdoba bez pliku modelu zostaje na liscie, zeby nie zniknela z zapisu
		add_item(k, pos, str_to_float(yaw), clamp(str_to_num(skin), 0, g_Kind[k][K_Skins] - 1));
	}
	fclose(f);
}

find_kind(const key[])
{
	for (new i = 0; i < sizeof g_Kind; i++)
		if (equal(g_Kind[i][K_Key], key)) return i;
	return -1;
}

save_items()
{
	new f = fopen(g_File, "wt");
	if (!f)
	{
		log_amx("Nie moge zapisac %s.", g_File);
		if (g_Ed) client_print_color(g_Ed, print_team_default, "%s Nie udało się zapisać układu, po zmianie mapy ozdoby znikną!", TAG);
		return;
	}
	fprintf(f, "; ozdoba x y z obrot kolor (zapisuje xmas_decor, komenda /ozdoby)^n");
	for (new i = 0; i < g_Num; i++)
		fprintf(f, "%s %.1f %.1f %.1f %.1f %d^n", g_Kind[g_Item[i][I_Kind]][K_Key], g_Item[i][I_X], g_Item[i][I_Y], g_Item[i][I_Z], g_Item[i][I_Yaw], g_Item[i][I_Skin]);
	fclose(f);
}

/* ---------------- Ozdoby ---------------- */

add_item(k, const Float:pos[3], Float:yaw, skin)
{
	new i = g_Num++;
	g_Item[i][I_Kind] = k;
	g_Item[i][I_Clear] = false;
	g_Item[i][I_Ent] = make_ent(k, false);
	g_Item[i][I_Lights] = make_ent(k, true);
	set_item(i, pos, yaw, skin);
}

set_item(i, const Float:pos[3], Float:yaw, skin)
{
	g_Item[i][I_X] = _:pos[0];
	g_Item[i][I_Y] = _:pos[1];
	g_Item[i][I_Z] = _:pos[2];
	g_Item[i][I_Yaw] = _:yaw;
	g_Item[i][I_Skin] = skin;
	put_ent(g_Item[i][I_Ent], g_Item[i][I_Kind], pos, yaw);
	put_ent(g_Item[i][I_Lights], g_Item[i][I_Kind], pos, yaw);
	show_item(i);
}

remove_item(i)
{
	kill_ent(g_Item[i][I_Ent]);
	kill_ent(g_Item[i][I_Lights]);
	g_Num--;
	// kolejnosc zostaje, zeby "cofnij ostatnia" dzialalo
	for (; i < g_Num; i++)
		for (new a = 0; a < Item; a++) g_Item[i][a] = g_Item[i + 1][a];
}

make_ent(k, bool:lights)
{
	if (lights ? !g_OkLights[k] : !g_Ok[k]) return 0;
	new ent = engfunc(EngFunc_CreateNamedEntity, g_InfoTarget);
	if (!pev_valid(ent)) return 0;

	new file[64];
	if (lights) model_path(g_Kind[k][K_Lights], file, charsmax(file));
	else model_path(g_Kind[k][K_Model], file, charsmax(file));
	set_pev(ent, pev_classname, CLASS);
	engfunc(EngFunc_SetModel, ent, file);
	set_pev(ent, pev_solid, SOLID_NOT);
	set_pev(ent, pev_movetype, MOVETYPE_NONE);
	return ent;
}

put_ent(ent, k, const Float:pos[3], Float:yaw)
{
	if (!ent || !pev_valid(ent)) return;
	new Float:v[3], Float:mins[3], Float:maxs[3];
	v[1] = yaw;
	set_pev(ent, pev_angles, v);
	// pelny rozmiar: serwer wysyla ozdobe, gdy widac dowolny jej kawalek
	mins[0] = mins[1] = -g_Kind[k][K_R];
	maxs[0] = maxs[1] = g_Kind[k][K_R];
	mins[2] = g_Kind[k][K_Lo] - g_Kind[k][K_Lift];
	maxs[2] = g_Kind[k][K_Hi] - g_Kind[k][K_Lift];
	engfunc(EngFunc_SetSize, ent, mins, maxs);
	v[0] = pos[0];
	v[1] = pos[1];
	v[2] = pos[2] + g_Kind[k][K_Lift];
	engfunc(EngFunc_SetOrigin, ent, v);
}

kill_ent(&ent)
{
	if (ent && pev_valid(ent)) engfunc(EngFunc_RemoveEntity, ent);
	ent = 0;
}

show_ent(ent, bool:on, skin)
{
	if (!ent || !pev_valid(ent)) return;
	new eff = pev(ent, pev_effects);
	set_pev(ent, pev_effects, on ? (eff & ~EF_NODRAW) : (eff | EF_NODRAW));
	set_pev(ent, pev_skin, skin);
}

bool:decor_on() return get_pcvar_num(cvOn) != 0;

show_item(i)
{
	new bool:on = decor_on() && i != g_Moving;
	new blink = (g_Blink + i) % COLORS;
	show_ent(g_Item[i][I_Ent], on, g_Kind[g_Item[i][I_Kind]][K_Blink] ? blink : g_Item[i][I_Skin]);
	show_ent(g_Item[i][I_Lights], on, blink);
}

public task_Blink()
{
	g_Blink = (g_Blink + 1) % COLORS;
	for (new i = 0; i < g_Num; i++) show_item(i);
}

// ktos stoi w srodku: ozdoba przezroczysta, zeby nie dalo sie w niej schowac
public task_Clear()
{
	if (!g_Num) return;
	new pl[32], n;
	get_players(pl, n, "a");
	static Float:o[32][3];
	for (new p = 0; p < n; p++) pev(pl[p], pev_origin, o[p]);

	for (new i = 0; i < g_Num; i++)
	{
		new k = g_Item[i][I_Kind], bool:clear = false;
		if (g_Kind[k][K_Wall] || !g_Item[i][I_Ent] || !pev_valid(g_Item[i][I_Ent])) continue;
		for (new p = 0; p < n && !clear; p++)
			clear = floatabs(o[p][0] - g_Item[i][I_X]) < g_Kind[k][K_R] && floatabs(o[p][1] - g_Item[i][I_Y]) < g_Kind[k][K_R]
				&& o[p][2] > g_Item[i][I_Z] - 36.0 && o[p][2] < g_Item[i][I_Z] + g_Kind[k][K_Hi] + 36.0;
		if (clear == g_Item[i][I_Clear]) continue;
		g_Item[i][I_Clear] = clear;
		set_pev(g_Item[i][I_Ent], pev_rendermode, clear ? kRenderTransTexture : kRenderNormal);
		set_pev(g_Item[i][I_Ent], pev_renderamt, clear ? 70.0 : 0.0);
	}
}

/* ---------------- Lista ozdob ---------------- */

public cmd_Open(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
	if (!g_Season)
	{
		client_print_color(id, print_team_default, "%s Ozdoby działają od 1 grudnia do 6 stycznia.", TAG);
		return PLUGIN_HANDLED;
	}
	if (g_Ed && g_Ed != id)
	{
		new name[32];
		get_user_name(g_Ed, name, charsmax(name));
		client_print_color(id, print_team_default, "%s Ozdoby ustawia teraz ^4%s^1.", TAG, name);
		return PLUGIN_HANDLED;
	}
	if (!decor_on()) client_print_color(id, print_team_default, "%s Ozdoby są teraz schowane (xmas_decor 0).", TAG);
	stop_edit();
	show_list(id, 0);
	return PLUGIN_HANDLED;
}

show_list(id, page)
{
	new title[96], info[8];
	formatex(title, charsmax(title), "\yOzdoby na mapie: \w%d/%d\y^nCo postawić?", g_Num, MAX_ITEMS);
	new menu = menu_create(title, "mh_List");
	for (new i = 0; i < sizeof g_Kind; i++)
	{
		if (!g_Ok[i]) continue;
		num_to_str(i, info, charsmax(info));
		menu_additem(menu, g_Kind[i][K_Name], info);
	}
	menu_additem(menu, "\yPrzenieś albo usuń postawioną", "e");
	menu_additem(menu, "\yCofnij ostatnio postawioną", "c");
	menu_additem(menu, "\rUsuń wszystkie z tej mapy", "u");
	menu_setprop(menu, MPROP_BACKNAME, "Wstecz");
	menu_setprop(menu, MPROP_NEXTNAME, "Dalej");
	menu_setprop(menu, MPROP_EXITNAME, "Wyjście");
	menu_display(id, menu, page);
}

public mh_List(id, menu, item)
{
	if (item < 0)
	{
		menu_destroy(menu);
		return PLUGIN_HANDLED;
	}
	new info[8], acc, cb;
	menu_item_getinfo(menu, item, acc, info, charsmax(info), .callback = cb);
	menu_destroy(menu);
	if (!allowed(id)) return PLUGIN_HANDLED;

	switch (info[0])
	{
		case 'e': start_edit(id, -1);
		case 'c':
		{
			if (g_Num)
			{
				client_print_color(id, print_team_default, "%s Usunięto: ^4%s^1.", TAG, g_Kind[g_Item[g_Num - 1][I_Kind]][K_Name]);
				remove_item(g_Num - 1);
				save_items();
			}
			show_list(id, item / 7);
		}
		case 'u':
		{
			new title[64];
			formatex(title, charsmax(title), "\rUsunąć wszystkie ozdoby (%d)?", g_Num);
			new m = menu_create(title, "mh_Confirm");
			menu_additem(m, "Nie");
			menu_additem(m, "Tak, usuń wszystkie");
			menu_setprop(m, MPROP_EXIT, MEXIT_NEVER);
			menu_display(id, m);
		}
		default: start_edit(id, str_to_num(info));
	}
	return PLUGIN_HANDLED;
}

public mh_Confirm(id, menu, item)
{
	menu_destroy(menu);
	if (item < 0 || !allowed(id)) return PLUGIN_HANDLED;
	if (item == 1)
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		log_amx("%s usunal wszystkie ozdoby (%d).", name, g_Num);
		while (g_Num) remove_item(g_Num - 1);
		save_items();
		client_print_color(id, print_team_default, "%s Wszystkie postawione ozdoby usunięte.", TAG);
	}
	show_list(id, 0);
	return PLUGIN_HANDLED;
}

// menu moglo zostac otwarte, a edytor w tym czasie zajal ktos inny albo zabrano flagi
bool:allowed(id) return (get_user_flags(id) & ACCESS) && (!g_Ed || g_Ed == id);

/* ---------------- Stawianie ---------------- */

// k = -1: sam wybor postawionych, bez podgladu nowej
start_edit(id, k)
{
	stop_edit();
	g_Ed = id;
	g_Rot = g_Up = 0.0;
	g_Skin = 0;
	pick_kind(k);
	g_Pack = register_forward(FM_AddToFullPack, "fw_AddToFullPack");
	set_task(0.1, "task_Ghost", TASK_GHOST, .flags = "b");
	refresh(true);
}

stop_edit()
{
	if (!g_Ed) return;
	remove_task(TASK_GHOST);
	unregister_forward(FM_AddToFullPack, g_Pack);
	kill_ent(g_Ghost);
	kill_ent(g_GhostLights);
	g_Ed = 0;
	g_Aimed = -1;
	drop_moving();
}

// przerwane przenoszenie: ozdoba wraca na stare miejsce
drop_moving()
{
	new i = g_Moving;
	g_Moving = -1;
	if (i >= 0) show_item(i);
}

pick_kind(k)
{
	kill_ent(g_Ghost);
	kill_ent(g_GhostLights);
	g_Sel = k;
	if (k < 0) return;
	g_Ghost = make_ent(k, false);
	g_GhostLights = make_ent(k, true);
}

public client_disconnected(id) if (id == g_Ed) stop_edit();

public fw_AddToFullPack(es, e, ent, host, flags, player, set)
{
	if (player || host == g_Ed || !ent || (ent != g_Ghost && ent != g_GhostLights)) return FMRES_IGNORED;
	forward_return(FMV_CELL, 0);
	return FMRES_SUPERCEDE;
}

public task_Ghost()
{
	// inne menu zakrylo nasze: konczymy, /ozdoby otwiera od nowa
	new menu, keys;
	get_user_menu(g_Ed, menu, keys);
	if (menu != g_MenuId)
	{
		stop_edit();
		return;
	}
	refresh(false);
}

refresh(bool:force)
{
	aim();
	if (g_Sel >= 0)
	{
		put_ent(g_Ghost, g_Sel, g_Pos, g_Yaw);
		put_ent(g_GhostLights, g_Sel, g_Pos, g_Yaw);
		show_ent(g_Ghost, true, g_Kind[g_Sel][K_Blink] ? g_Blink : g_Skin);
		show_ent(g_GhostLights, true, g_Blink);
		if (g_Ghost)
		{
			static const Float:good[3] = { 0.0, 255.0, 60.0 }, Float:bad[3] = { 255.0, 30.0, 0.0 };
			set_pev(g_Ghost, pev_renderfx, kRenderFxGlowShell);
			if (g_CanPlace) set_pev(g_Ghost, pev_rendercolor, good);
			else set_pev(g_Ghost, pev_rendercolor, bad);
			set_pev(g_Ghost, pev_renderamt, 8.0);
		}
	}
	show_edit(force);
}

// liczy miejsce podgladu i wskazana ozdobe
aim()
{
	new Float:eye[3], Float:v[3], Float:dir[3], Float:end[3], Float:n[3], Float:frac, tr = create_tr2();
	pev(g_Ed, pev_origin, eye);
	pev(g_Ed, pev_view_ofs, v);
	for (new a = 0; a < 3; a++) eye[a] += v[a];
	pev(g_Ed, pev_v_angle, v);
	angle_vector(v, ANGLEVECTOR_FORWARD, dir);
	for (new a = 0; a < 3; a++) end[a] = eye[a] + dir[a] * REACH;
	engfunc(EngFunc_TraceLine, eye, end, IGNORE_MONSTERS, g_Ed, tr);
	get_tr2(tr, TR_flFraction, frac);
	get_tr2(tr, TR_vecEndPos, end);
	get_tr2(tr, TR_vecPlaneNormal, n);

	g_Aimed = find_aimed(eye, dir, frac * REACH);
	g_CanPlace = false;
	if (g_Sel >= 0)
	{
		g_CanPlace = frac < 1.0 && !get_tr2(tr, TR_StartSolid) && engfunc(EngFunc_PointContents, end) != CONTENTS_SKY;
		if (g_Kind[g_Sel][K_Wall])
		{
			if (floatabs(n[2]) > 0.3) g_CanPlace = false;
			else g_Yaw = floatatan2(n[1], n[0], degrees);
			for (new a = 0; a < 3; a++) end[a] += n[a] * 0.5;
		}
		else
		{
			g_Yaw = v[1] + 180.0 + g_Rot;
			// celowanie w sciane: odsun od niej i postaw na ziemi pod spodem
			if (g_CanPlace && n[2] < 0.7)
			{
				new Float:down[3];
				for (new a = 0; a < 3; a++) down[a] = end[a] += n[a] * (a < 2 ? g_Kind[g_Sel][K_R] * 0.8 : 1.0);
				down[2] -= 4096.0;
				engfunc(EngFunc_TraceLine, end, down, IGNORE_MONSTERS, g_Ed, tr);
				get_tr2(tr, TR_flFraction, frac);
				if (frac >= 1.0 || get_tr2(tr, TR_StartSolid)) g_CanPlace = false;
				else get_tr2(tr, TR_vecEndPos, end);
			}
		}
		// zapis trzyma obrot w zakresie -180..180
		while (g_Yaw > 180.0) g_Yaw -= 360.0;
		while (g_Yaw < -180.0) g_Yaw += 360.0;
		g_Pos = end;
		g_Pos[2] += g_Up;
	}
	free_tr2(tr);
}

find_aimed(const Float:eye[3], const Float:dir[3], Float:reach)
{
	new best = -1, Float:min = 1.1;
	for (new i = 0; i < g_Num; i++)
	{
		if (i == g_Moving) continue;
		new k = g_Item[i][I_Kind];
		new Float:half = (g_Kind[k][K_Hi] - g_Kind[k][K_Lo]) / 2.0;
		new Float:c[3], Float:t;
		c[0] = g_Item[i][I_X] - eye[0];
		c[1] = g_Item[i][I_Y] - eye[1];
		c[2] = g_Item[i][I_Z] + g_Kind[k][K_Lo] + half - eye[2];
		t = c[0] * dir[0] + c[1] * dir[1] + c[2] * dir[2];
		if (t <= 0.0 || t > reach + g_Kind[k][K_R] + half) continue;
		for (new a = 0; a < 3; a++) c[a] -= dir[a] * t;
		new Float:score = floatmax(floatsqroot(c[0] * c[0] + c[1] * c[1]) / g_Kind[k][K_R], floatabs(c[2]) / half);
		if (score < min)
		{
			min = score;
			best = i;
		}
	}
	return best;
}

show_edit(bool:force)
{
	static text[512];
	new len, keys = MENU_KEY_9 | MENU_KEY_0, max = charsmax(text);
	new name[32] = "Wyceluj w ozdobę";
	if (g_Sel >= 0) copy(name, charsmax(name), g_Kind[g_Sel][K_Name]);
	len = formatex(text, max, "\y%s \d(%d/%d)^n", name, g_Num, MAX_ITEMS);
	if (g_Sel >= 0)
	{
		new bool:full = g_Moving < 0 && g_Num >= MAX_ITEMS;
		new bool:ok = g_CanPlace && !full;
		if (ok) keys |= MENU_KEY_1;
		len += formatex(text[len], max - len, "^n%s1. %s%s^n", ok ? "\r" : "\d", ok ? "\w" : "\d",
			full ? "Limit ozdób na mapie" : ok ? (g_Moving < 0 ? "Postaw tutaj" : "Przenieś tutaj") : g_Kind[g_Sel][K_Wall] ? "Wyceluj w ścianę" : "Tu się nie zmieści");
		if (!g_Kind[g_Sel][K_Wall])
		{
			keys |= MENU_KEY_2 | MENU_KEY_3;
			len += formatex(text[len], max - len, "\r2. \wObróć w lewo^n\r3. \wObróć w prawo^n");
		}
		keys |= MENU_KEY_4 | MENU_KEY_5;
		len += formatex(text[len], max - len, "\r4. \wWyżej^n\r5. \wNiżej \d(%d)^n", floatround(g_Up));
		if (g_Kind[g_Sel][K_Skins] > 1)
		{
			keys |= MENU_KEY_6;
			len += formatex(text[len], max - len, "\r6. \wZmień kolor \d(%d/%d)^n", g_Skin + 1, g_Kind[g_Sel][K_Skins]);
		}
	}
	if (g_Aimed >= 0 && g_Moving < 0)
	{
		keys |= MENU_KEY_7 | MENU_KEY_8;
		new k = g_Item[g_Aimed][I_Kind];
		len += formatex(text[len], max - len, "^n\r7. \wPrzenieś: \y%s^n\r8. \wUsuń: \y%s^n", g_Kind[k][K_Name], g_Kind[k][K_Name]);
	}
	formatex(text[len], max - len, "^n\r9. \w%s^n\r0. \wWyjście", g_Moving < 0 ? "Lista ozdób" : "Zostaw na starym miejscu");

	if (!force && equal(text, g_LastText)) return;
	copy(g_LastText, charsmax(g_LastText), text);
	show_menu(g_Ed, keys, text, -1, MENU_NAME);
}

public mh_Edit(id, key)
{
	if (id != g_Ed) return PLUGIN_HANDLED;
	if (!allowed(id))
	{
		stop_edit();
		return PLUGIN_HANDLED;
	}
	switch (key)
	{
		case 0: place();
		case 1: g_Rot += TURN;
		case 2: g_Rot -= TURN;
		case 3: g_Up = floatmin(g_Up + LIFT_STEP, 400.0);
		case 4: g_Up = floatmax(g_Up - LIFT_STEP, -100.0);
		case 5: if (g_Sel >= 0) g_Skin = (g_Skin + 1) % g_Kind[g_Sel][K_Skins];
		case 6: if (g_Aimed >= 0 && g_Moving < 0) take(g_Aimed);
		case 7:
		{
			if (g_Aimed >= 0 && g_Moving < 0)
			{
				remove_item(g_Aimed);
				save_items();
			}
		}
		case 8:
		{
			new bool:moved = g_Moving >= 0;
			stop_edit();
			if (moved) start_edit(id, -1);
			else show_list(id, 0);
			return PLUGIN_HANDLED;
		}
		case 9:
		{
			stop_edit();
			return PLUGIN_HANDLED;
		}
	}
	refresh(true);
	return PLUGIN_HANDLED;
}

// stawia tam, gdzie admin widzial podglad (liczony ostatnio, najwyzej 0,1 s temu)
place()
{
	if (g_Sel < 0 || !g_CanPlace) return;
	if (g_Moving >= 0)
	{
		new i = g_Moving;
		g_Moving = -1;
		set_item(i, g_Pos, g_Yaw, g_Skin);
		pick_kind(-1);
	}
	else
	{
		if (g_Num >= MAX_ITEMS) return;
		add_item(g_Sel, g_Pos, g_Yaw, g_Skin);
	}
	save_items();
}

take(i)
{
	new Float:ang[3];
	pev(g_Ed, pev_v_angle, ang);
	pick_kind(g_Item[i][I_Kind]);
	g_Skin = g_Item[i][I_Skin];
	g_Rot = g_Item[i][I_Yaw] - ang[1] - 180.0;   // podglad zaczyna z tym samym obrotem
	g_Up = 0.0;
	g_Moving = i;
	show_item(i);
}
