/*
 * KlasykCS.pl - wlasny wybor druzyny zamiast okna "SELECT TEAM"
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Nowy gracz widzi plansze zawieszona przed kamera: liczba graczy i wynik obu
 * druzyn na zywo. Wybiera kursorem i lewym przyciskiem myszy albo klawiszem
 * (1, 2, 3 = auto, 4 = obserwuj).
 * Postac jest losowana, drugiego okna nie ma. Pod klawiszem M (w trakcie gry)
 * i bez plikow .spr to samo menu jest tekstowe.
 *
 * O wejsciu do druzyny decyduje gra: wtyczka wysyla zwykle "jointeam", wiec
 * limity, balans i zmiana raz na runde dzialaja jak dotad. Gdy gra odmowi,
 * menu wraca. Boty nie sa ruszane.
 *
 * Plansza to sprite'y wysylane tylko wybierajacym (AddToFullPack). Widok gracza
 * jest na ten czas przypiety do nieruchomej kamery (SetView), wiec ruch myszy
 * nie obraca obrazu, a serwer nadal dostaje katy z klienta. Ich zmiana przesuwa
 * kursor, osobny u kazdego gracza.
 *
 * Cvary: klasyk_druzyny 1 (0 = zwykle okno gry, 1 = tylko admini, 2 = wszyscy)
 *        klasyk_druzyny_grafika 1 (0 = zawsze menu tekstowe)
 *        klasyk_druzyny_mysz 14 (szybkosc kursora)
 *
 * Wymaga: AMX Mod X 1.10, moduly cstrike i fakemeta
 */

#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <fakemeta>

#define PLUGIN  "KlasykCS Druzyny"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define SPR_KARTY  "sprites/klasykcs/klasyk_druzyny_karty.spr"
#define SPR_PASKI  "sprites/klasykcs/klasyk_druzyny_paski.spr"
#define SPR_CYFRY  "sprites/klasykcs/klasyk_druzyny_cyfry.spr"
#define SPR_KURSOR "sprites/klasykcs/klasyk_druzyny_kursor.spr"

#define MENU_NAME  "KlasykDruzyny"
#define TASK_OPEN  7100
#define TASK_CLASS 7200
#define TASK_VIEW  7300
#define TASK_CLICK 7400

// okna gry (pierwszy bajt wiadomosci VGUIMenu)
#define VGUI_TEAM     2
#define VGUI_CLASS_T  26
#define VGUI_CLASS_CT 27

// Skale sprite'ow sa wielokrotnoscia 1/256, bo z taka dokladnoscia widzi je klient.
// Cyfry wisza blizej kamery niz karty, a kursor najblizej, zeby rysowaly sie na wierzchu.
#define CARD_DIST  88.0
#define CARD_SCALE 0.203125      // 52/256
#define NUM_SCALE  0.12109375    // 31/256
#define CUR_SCALE  0.08984375    // 23/256

#define DIGIT_STEP 26.0          // odstep cyfr w pikselach planszy

enum { MODE_NONE, MODE_TEXT, MODE_BOARD };

enum _:PART { P_SPR, P_FRAME, Float:P_X, Float:P_Y };   // srodek w pikselach planszy, od srodka ekranu, y w gore

new const g_Part[][PART] = {
	{ 0, 0, -128.0,    0.0 },    // karta TT
	{ 0, 1,  128.0,    0.0 },    // karta CT
	{ 1, 0, -127.5,  160.0 },    // naglowek, lewa polowa (zakladka 1 px, zeby nie bylo szwu)
	{ 1, 1,  127.5,  160.0 },    // naglowek, prawa polowa
	{ 1, 2, -128.0, -160.0 },    // 3 auto
	{ 1, 3,  128.0, -160.0 }     // 4 obserwuj
};

#define PARTS   sizeof g_Part
new const g_PartField[PARTS] = { 1, 2, 0, 0, 3, 4 };   // H_*
#define NUMBERS 4                // gracze TT, wynik TT, gracze CT, wynik CT
#define E_CURSOR (PARTS + NUMBERS * 2)
#define E_CAMERA (E_CURSOR + 1)  // niewidoczny punkt, z ktorego patrzy wybierajacy
#define ENTS     (E_CAMERA + 1)

// zasieg kursora i srodek strzalki wzgledem jej czubka, w pikselach planszy
#define CUR_MAX_X 262.0
#define CUR_MAX_Y 200.0
#define CUR_TIP_X 11.0
#define CUR_TIP_Y 14.0

enum { H_NONE, H_T, H_CT, H_AUTO, H_SPECT };   // pole pod kursorem

new const Float:g_NumX[NUMBERS] = { -186.0, -70.0, 70.0, 186.0 };
#define NUM_Y -76.0

new g_Ent[ENTS], bool:g_EntOn[ENTS];
new g_FirstEnt, g_LastEnt;       // zakres numerow, szybkie odrzucenie w AddToFullPack

new Float:g_CamOrg[3], Float:g_CamAng[3], Float:g_CamF[3], Float:g_CamR[3], Float:g_CamU[3];
new Float:g_CurX[33], Float:g_CurY[33], Float:g_LastAng[33][3];
new g_Hover[33], g_Picked[33], g_Buttons[33], bool:g_Tracking[33], bool:g_HasAng[33], bool:g_Full[3];

new g_Mode[33], g_Keys[33], g_LastSig[33];
new g_Players[3], g_Score[3];    // indeksy 1 = TT, 2 = CT
new bool:g_Files, bool:g_Ready;
new g_Forward, g_ForwardCmd, g_MaxPlayers, g_HudSync;
new cvOn, cvBoard, cvLimit, cvMouse;

public plugin_precache()
{
	// precache_model bez pliku wywraca serwer, dlatego najpierw sprawdzamy
	if (!file_exists(SPR_KARTY) || !file_exists(SPR_PASKI) || !file_exists(SPR_CYFRY) || !file_exists(SPR_KURSOR))
	{
		log_amx("Brak plikow sprites/klasykcs/klasyk_druzyny_*.spr - menu bedzie tekstowe.");
		return;
	}
	precache_model(SPR_KARTY);
	precache_model(SPR_PASKI);
	precache_model(SPR_CYFRY);
	precache_model(SPR_KURSOR);
	g_Files = true;
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvOn    = register_cvar("klasyk_druzyny", "1");
	cvBoard = register_cvar("klasyk_druzyny_grafika", "1");
	cvMouse = register_cvar("klasyk_druzyny_mysz", "14");
	cvLimit = get_cvar_pointer("mp_limitteams");

	register_message(get_user_msgid("VGUIMenu"), "msg_VGUIMenu");
	register_message(get_user_msgid("ShowMenu"), "msg_ShowMenu");
	register_event("TeamScore", "ev_TeamScore", "a");
	register_menucmd(register_menuid(MENU_NAME), 1023, "menu_Team");

	g_MaxPlayers = get_maxplayers();
	g_HudSync = CreateHudSyncObj();

	if (g_Files && find_camera()) make_board();
	set_task(1.0, "task_Refresh", .flags = "b");
}

public client_putinserver(id) reset_player(id);
public client_disconnected(id) reset_player(id);

reset_player(id)
{
	g_Mode[id] = MODE_NONE;
	remove_task(id + TASK_OPEN);
	remove_task(id + TASK_CLASS);
	remove_task(id + TASK_VIEW);
	remove_task(id + TASK_CLICK);
	update_forward();
}

bool:handles(id)
{
	if (id < 1 || id > g_MaxPlayers || !is_user_connected(id) || is_user_bot(id) || is_user_hltv(id)) return false;
	new mode = get_pcvar_num(cvOn);
	return mode >= 2 || (mode == 1 && is_user_admin(id));
}

/* ---------------- Przechwycenie okien gry ---------------- */

public msg_VGUIMenu(msgid, dest, id)
{
	new type = get_msg_arg_int(1);
	if (type != VGUI_TEAM && type != VGUI_CLASS_T && type != VGUI_CLASS_CT) return PLUGIN_CONTINUE;
	if (!handles(id)) return PLUGIN_CONTINUE;

	if (type == VGUI_TEAM) open_later(id, get_msg_arg_int(2));
	else class_later(id);
	return PLUGIN_HANDLED;
}

// gracze z _vgui_menus 0 dostaja te same menu jako tekst
public msg_ShowMenu(msgid, dest, id)
{
	if (get_msg_args() < 4) return PLUGIN_CONTINUE;

	new txt[32];
	get_msg_arg_string(4, txt, charsmax(txt));
	if (txt[0] != '#') return PLUGIN_CONTINUE;

	new bool:team = contain(txt, "Team_Select") != -1;
	if (!team && !equal(txt, "#Terrorist_Select") && !equal(txt, "#CT_Select")) return PLUGIN_CONTINUE;
	if (!handles(id)) return PLUGIN_CONTINUE;

	if (team) open_later(id, get_msg_arg_int(1));
	else class_later(id);
	return PLUGIN_HANDLED;
}

// gra ustawia swoj stan dopiero po wyslaniu okna, stad krotkie opoznienie
open_later(id, keys)
{
	g_Keys[id] = keys;
	remove_task(id + TASK_OPEN);
	set_task(0.1, "task_Open", id + TASK_OPEN);
}

class_later(id)
{
	remove_task(id + TASK_CLASS);
	set_task(0.1, "task_Class", id + TASK_CLASS);
}

public task_Class(taskid)
{
	new id = taskid - TASK_CLASS;
	if (!is_user_connected(id)) return;

	new slot[2];
	slot[0] = '0' + random_num(1, 4);
	engclient_cmd(id, "joinclass", slot);
}

public task_Open(taskid)
{
	new id = taskid - TASK_OPEN;
	if (!is_user_connected(id)) return;

	count_teams();
	// plansza tylko przed wejsciem do gry; w trakcie gracz musi widziec, co sie dzieje
	new bool:was = g_Mode[id] == MODE_BOARD;
	g_Mode[id] = (g_Ready && get_pcvar_num(cvBoard) && cs_get_user_team(id) == CS_TEAM_UNASSIGNED) ? MODE_BOARD : MODE_TEXT;
	if (g_Mode[id] == MODE_BOARD)
	{
		update_board();
		if (!was) start_cursor(id);
	}
	update_forward();
	show_team_menu(id);
}

/* ---------------- Menu ---------------- */

public ev_TeamScore()
{
	new team[2];
	read_data(1, team, charsmax(team));
	if (team[0] == 'T') g_Score[1] = read_data(2);
	else if (team[0] == 'C') g_Score[2] = read_data(2);
}

count_teams()
{
	g_Players[1] = g_Players[2] = 0;
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i)) continue;
		new t = _:cs_get_user_team(i);
		if (t == 1 || t == 2) g_Players[t]++;
	}
}

// ta sama regula co w grze (TeamStacked); tu sluzy tylko do wyszarzenia
bool:is_full(team, current)
{
	new limit = cvLimit ? get_pcvar_num(cvLimit) : 0;
	if (!limit || team == current) return false;
	if (current == 1 || current == 2) limit--;
	return g_Players[team] + 1 > g_Players[3 - team] + limit;
}

show_team_menu(id)
{
	new current = _:cs_get_user_team(id);
	new bool:joined = current != 0;
	new bool:spect = (g_Keys[id] & MENU_KEY_6) != 0;

	// 5 i 6 dzialaja tez po staremu
	new keys = MENU_KEY_1 | MENU_KEY_2 | MENU_KEY_3 | MENU_KEY_5;
	if (spect)  keys |= MENU_KEY_4 | MENU_KEY_6;
	if (joined) keys |= MENU_KEY_0;

	g_LastSig[id] = signature();

	if (g_Mode[id] == MODE_BOARD)
	{
		show_menu(id, keys, " ", -1, MENU_NAME);
		show_hint(id, spect);
		return;
	}

	new txt[400], len;
	len = formatex(txt, charsmax(txt), "\yKLASYK\wCS.PL  \dWybierz stronę^n^n");
	len += team_line(txt[len], charsmax(txt) - len, 1, "TERRORYŚCI", current);
	len += team_line(txt[len], charsmax(txt) - len, 2, "ANTYTERRORYŚCI", current);
	len += formatex(txt[len], charsmax(txt) - len, "^n\r3 \wAUTO \d- tam, gdzie brakuje ludzi^n");
	if (spect)  len += formatex(txt[len], charsmax(txt) - len, "\r4 \wOBSERWUJ^n");
	if (joined) len += formatex(txt[len], charsmax(txt) - len, "^n\r0 \wZamknij");
	show_menu(id, keys, txt, -1, MENU_NAME);
}

team_line(out[], size, team, const name[], current)
{
	if (is_full(team, current))
		return formatex(out, size, "\d%d %s - komplet (%d), wynik %d^n", team, name, g_Players[team], g_Score[team]);
	return formatex(out, size, "\r%d \w%s%s  \y%d \dgraczy, wynik \y%d^n", team, name, team == current ? " \d(tu grasz)" : "", g_Players[team], g_Score[team]);
}

// podpis pod plansza; wystarcza do wyboru takze temu, kto nie pobral grafiki
show_hint(id, bool:spect)
{
	new t[24], ct[24];
	formatex(t, charsmax(t), is_full(1, 0) ? "komplet" : "%d", g_Players[1]);
	formatex(ct, charsmax(ct), is_full(2, 0) ? "komplet" : "%d", g_Players[2]);
	set_hudmessage(255, 255, 255, -1.0, 0.86, 0, 0.0, 1.3, 0.0, 0.1, -1);
	ShowSyncHudMsg(id, g_HudSync, "Kliknij myszką albo naciśnij:  1 TT (%s)   2 CT (%s)   3 auto%s", t, ct, spect ? "   4 obserwuj" : "");
}

public menu_Team(id, key)
{
	new bool:spect = (g_Keys[id] & MENU_KEY_6) != 0;
	new slot[2];
	switch (key)
	{
		case 0: slot = "1";
		case 1: slot = "2";
		case 2, 4: slot = "5";
		case 3, 5: { if (spect) slot = "6"; }
	}

	close_menu(id);
	if (!slot[0]) return PLUGIN_CONTINUE;   // 0 = zamknij, gra sprzata swoj stan sama

	engclient_cmd(id, "jointeam", slot);
	return PLUGIN_HANDLED;
}

close_menu(id)
{
	if (g_Mode[id] == MODE_BOARD)
	{
		ClearSyncHud(id, g_HudSync);
		remove_task(id + TASK_VIEW);
		engfunc(EngFunc_SetView, id, id);

		// mysz obracala gracza za plansza: do czasu wejscia do gry ma patrzec jak kamera
		if (cs_get_user_team(id) == CS_TEAM_UNASSIGNED)
		{
			set_pev(id, pev_angles, g_CamAng);
			set_pev(id, pev_v_angle, g_CamAng);
			set_pev(id, pev_fixangle, 1);
		}
	}
	g_Mode[id] = MODE_NONE;
	update_forward();
}

signature()
{
	return g_Players[1] | (g_Players[2] << 6) | ((g_Score[1] & 1023) << 12) | ((g_Score[2] & 1023) << 22);
}

public task_Refresh()
{
	new bool:any;
	for (new id = 1; id <= g_MaxPlayers; id++) if (g_Mode[id]) { any = true; break; }
	if (!any) return;

	count_teams();
	update_board();

	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!g_Mode[id] || !is_user_connected(id)) continue;

		new bool:joined = cs_get_user_team(id) != CS_TEAM_UNASSIGNED;
		if (joined && g_Mode[id] == MODE_BOARD) { close_menu(id); continue; }

		new menu, newmenu;
		player_menu_info(id, menu, newmenu);
		if (menu != get_menu_id())
		{
			// inne menu na ekranie: grajacemu odpuszczamy, nowemu wracamy po jego zamknieciu
			if (joined) close_menu(id);
			else if (!menu && newmenu < 0) show_team_menu(id);
			continue;
		}

		if (g_LastSig[id] != signature()) show_team_menu(id);
		else if (g_Mode[id] == MODE_BOARD) show_hint(id, (g_Keys[id] & MENU_KEY_6) != 0);
	}
}

get_menu_id()
{
	static menu;
	if (!menu) menu = register_menuid(MENU_NAME);
	return menu;
}

/* ---------------- Kursor ---------------- */

start_cursor(id)
{
	g_CurX[id] = g_CurY[id] = 0.0;
	g_Hover[id] = H_NONE;
	g_Buttons[id] = IN_ATTACK;      // przycisk trzymany od wczesniej nie jest kliknieciem
	g_Tracking[id] = g_HasAng[id] = false;

	// gra co 6 s przeskakuje na kolejna kamere i obraca gracza, co szarpaloby kursorem
	set_ent_data_float(id, "CBasePlayer", "m_fIntroCamTime", 0.0);
	engfunc(EngFunc_SetOrigin, id, g_CamOrg);

	// klient musi najpierw dostac kamere, dopiero potem mozna przez nia patrzec
	remove_task(id + TASK_VIEW);
	set_task(0.2, "task_View", id + TASK_VIEW);
}

public task_View(taskid)
{
	new id = taskid - TASK_VIEW;
	if (!is_user_connected(id) || g_Mode[id] != MODE_BOARD) return;

	engfunc(EngFunc_SetView, id, g_Ent[E_CAMERA]);
	g_Tracking[id] = true;
}

public fw_CmdStart(id, uc, seed)
{
	if (id < 1 || id > g_MaxPlayers || g_Mode[id] != MODE_BOARD) return FMRES_IGNORED;

	new Float:ang[3];
	get_uc(uc, UC_ViewAngles, ang);
	new buttons = get_uc(uc, UC_Buttons);
	new bool:click = (buttons & IN_ATTACK) && !(g_Buttons[id] & IN_ATTACK);
	g_Buttons[id] = buttons;

	if (g_Tracking[id] && g_HasAng[id])
	{
		new Float:yaw = ang[1] - g_LastAng[id][1], Float:pitch = ang[0] - g_LastAng[id][0];
		if (yaw > 180.0) yaw -= 360.0;
		else if (yaw < -180.0) yaw += 360.0;

		// wiekszy skok to obrot narzucony przez gre, nie ruch reki
		if (floatabs(yaw) < 60.0 && floatabs(pitch) < 60.0)
		{
			new Float:speed = get_pcvar_float(cvMouse);
			g_CurX[id] = floatclamp(g_CurX[id] - yaw * speed, -CUR_MAX_X, CUR_MAX_X);
			g_CurY[id] = floatclamp(g_CurY[id] - pitch * speed, -CUR_MAX_Y, CUR_MAX_Y);
		}
	}
	g_HasAng[id] = true;
	g_LastAng[id] = ang;
	g_Hover[id] = field_at(g_CurX[id], g_CurY[id], (g_Keys[id] & MENU_KEY_6) != 0);

	// wybor poza ta funkcja: konczy sie wyrejestrowaniem forwardu
	if (click && g_Tracking[id] && g_Hover[id] && !task_exists(id + TASK_CLICK))
	{
		g_Picked[id] = g_Hover[id];
		set_task(0.1, "task_Click", id + TASK_CLICK);
	}
	return FMRES_IGNORED;
}

public task_Click(taskid)
{
	new id = taskid - TASK_CLICK;
	if (!is_user_connected(id) || g_Mode[id] != MODE_BOARD) return;

	show_menu(id, 0, "^n", 1);      // klawisze menu nie sa juz potrzebne
	menu_Team(id, g_Picked[id] - 1);
}

field_at(Float:x, Float:y, bool:spect)
{
	if (floatabs(x) < 4.0 || floatabs(x) > 252.0) return H_NONE;
	if (floatabs(y) <= 124.0) return x < 0.0 ? H_T : H_CT;
	if (y < -131.0 && y > -189.0) return x < 0.0 ? H_AUTO : (spect ? H_SPECT : H_NONE);
	return H_NONE;
}

/* ---------------- Plansza ---------------- */

// pierwsza kamera powitalna mapy; bez niej zostaje menu tekstowe
bool:find_camera()
{
	new cam = engfunc(EngFunc_FindEntityByString, -1, "classname", "trigger_camera");
	if (!pev_valid(cam)) return false;

	new name[32];
	pev(cam, pev_target, name, charsmax(name));
	if (!name[0]) return false;
	new target = engfunc(EngFunc_FindEntityByString, -1, "targetname", name);
	if (!pev_valid(target)) return false;

	new Float:dir[3];
	pev(cam, pev_origin, g_CamOrg);
	pev(target, pev_origin, dir);
	for (new a = 0; a < 3; a++) dir[a] -= g_CamOrg[a];
	vector_to_angle(dir, g_CamAng);
	g_CamAng[0] = -g_CamAng[0];
	if (g_CamAng[0] < -180.0) g_CamAng[0] += 360.0;
	g_CamAng[2] = 0.0;

	angle_vector(g_CamAng, ANGLEVECTOR_FORWARD, g_CamF);
	angle_vector(g_CamAng, ANGLEVECTOR_RIGHT, g_CamR);
	angle_vector(g_CamAng, ANGLEVECTOR_UP, g_CamU);
	return true;
}

// miejsce w swiecie dla punktu planszy; skala wyznacza tez odleglosc od kamery
place(ent, Float:x, Float:y, Float:scale)
{
	new Float:org[3], Float:dist = CARD_DIST * scale / CARD_SCALE;
	for (new a = 0; a < 3; a++)
		org[a] = g_CamOrg[a] + g_CamF[a] * dist + (g_CamR[a] * x + g_CamU[a] * y) * scale;
	engfunc(EngFunc_SetOrigin, ent, org);
}

make_board()
{
	new const spr[][] = { SPR_KARTY, SPR_PASKI, SPR_CYFRY, SPR_KURSOR };

	for (new i = 0; i < ENTS; i++)
	{
		new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
		if (!pev_valid(ent)) return;
		g_Ent[i] = ent;
		if (!g_FirstEnt || ent < g_FirstEnt) g_FirstEnt = ent;
		if (ent > g_LastEnt) g_LastEnt = ent;

		new bool:part = i < PARTS;
		set_pev(ent, pev_classname, "klasyk_druzyny");
		engfunc(EngFunc_SetModel, ent, spr[part ? g_Part[i][P_SPR] : (i == E_CURSOR ? 3 : 2)]);
		set_pev(ent, pev_solid, SOLID_NOT);
		set_pev(ent, pev_movetype, MOVETYPE_NONE);
		set_pev(ent, pev_scale, part ? CARD_SCALE : (i == E_CURSOR ? CUR_SCALE : NUM_SCALE));
		set_pev(ent, pev_frame, part ? float(g_Part[i][P_FRAME]) : 0.0);
		set_pev(ent, pev_framerate, 0.0);
		set_pev(ent, pev_rendermode, kRenderTransAlpha);
		set_pev(ent, pev_renderamt, part ? 242.0 : 255.0);
		set_pev(ent, pev_rendercolor, Float:{ 255.0, 255.0, 255.0 });
		set_pev(ent, pev_effects, EF_NODRAW);

		if (part)
		{
			g_EntOn[i] = true;
			place(ent, g_Part[i][P_X], g_Part[i][P_Y], CARD_SCALE);
		}
	}
	g_EntOn[E_CURSOR] = g_EntOn[E_CAMERA] = true;

	new cam = g_Ent[E_CAMERA];
	set_pev(cam, pev_rendermode, kRenderTransTexture);
	set_pev(cam, pev_renderamt, 0.0);
	set_pev(cam, pev_angles, g_CamAng);
	engfunc(EngFunc_SetOrigin, cam, g_CamOrg);
	g_Ready = true;
}

update_board()
{
	if (!g_Ready) return;

	set_number(0, g_Players[1]);
	set_number(1, g_Score[1]);
	set_number(2, g_Players[2]);
	set_number(3, g_Score[2]);

	g_Full[1] = is_full(1, 0);
	g_Full[2] = is_full(2, 0);
}

set_number(n, value)
{
	value = clamp(value, 0, 99);
	new a = PARTS + n * 2, bool:two = value >= 10;

	g_EntOn[a] = true;
	g_EntOn[a + 1] = two;
	place(g_Ent[a], two ? g_NumX[n] - DIGIT_STEP * 0.5 : g_NumX[n], NUM_Y, NUM_SCALE);
	place(g_Ent[a + 1], g_NumX[n] + DIGIT_STEP * 0.5, NUM_Y, NUM_SCALE);
	set_pev(g_Ent[a], pev_frame, float(two ? value / 10 : value));
	set_pev(g_Ent[a + 1], pev_frame, float(value % 10));
}

// AddToFullPack leci dla kazdej pary obiekt-gracz, wiec dziala tylko, gdy ktos wybiera
update_forward()
{
	if (!g_Ready) return;

	new bool:need;
	for (new id = 1; id <= g_MaxPlayers; id++) if (g_Mode[id] == MODE_BOARD) { need = true; break; }

	if (need && !g_Forward)
	{
		g_Forward = register_forward(FM_AddToFullPack, "fw_AddToFullPack");
		g_ForwardCmd = register_forward(FM_CmdStart, "fw_CmdStart");
	}
	else if (!need && g_Forward)
	{
		unregister_forward(FM_AddToFullPack, g_Forward);
		unregister_forward(FM_CmdStart, g_ForwardCmd);
		g_Forward = g_ForwardCmd = 0;
	}
	else return;

	for (new i = 0; i < ENTS; i++) set_pev(g_Ent[i], pev_effects, need ? EF_NOINTERP : EF_NODRAW);
}

public fw_AddToFullPack(es, e, ent, host, flags, player, set)
{
	if (ent < g_FirstEnt || ent > g_LastEnt || player) return FMRES_IGNORED;

	new i;
	while (i < ENTS && g_Ent[i] != ent) i++;
	if (i == ENTS) return FMRES_IGNORED;

	if (host < 1 || host > g_MaxPlayers || g_Mode[host] != MODE_BOARD || !g_EntOn[i])
	{
		forward_return(FMV_CELL, 0);
		return FMRES_SUPERCEDE;
	}

	if (i == E_CAMERA) return FMRES_IGNORED;
	if (i == E_CURSOR)
	{
		place(ent, g_CurX[host] + CUR_TIP_X, g_CurY[host] - CUR_TIP_Y, CUR_SCALE);
		return FMRES_IGNORED;
	}

	// jasne jest pole pod kursorem, reszta przygasa; pelna druzyna zawsze ciemna
	new field = i < PARTS ? g_PartField[i] : (i < PARTS + 4 ? H_T : H_CT);
	new Float:c = 255.0;
	if (field && g_Hover[host] && g_Hover[host] != field) c = 150.0;
	if (i < 2 && g_Full[i + 1]) c = field == g_Hover[host] ? 120.0 : 90.0;

	new Float:color[3];
	color[0] = color[1] = color[2] = c;
	set_pev(ent, pev_rendercolor, color);
	return FMRES_IGNORED;
}
