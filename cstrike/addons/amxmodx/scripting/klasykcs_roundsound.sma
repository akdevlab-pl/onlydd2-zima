/*
 *  KlasykCS RoundSound  1.2
 *  Plik sklada publiczne/round_sound/na_serwer.py, poprawki robic w wersji publicznej.
 *  Autor: AK-DeVLab
 *  Strona: AK-DevLab.pl
 *
 *  OPIS
 *    Muzyka na koniec rundy bez zadnych list i plikow konfiguracyjnych. Wystarczy
 *    wrzucic MP3 do folderow i zmienic mape:
 *      cstrike/sound/klasykcs/rs/tt/      wygrana terrorystow
 *      cstrike/sound/klasykcs/rs/ct/      wygrana antyterrorystow
 *      cstrike/sound/klasykcs/rs/oba/     gra po wygranej obu druzyn
 *      cstrike/sound/klasykcs/rs/de_dust2/   jak oba, ale tylko na tej mapie
 *    Tytul na czacie wtyczka czyta z samego MP3 (znaczniki ID3), nie trzeba go
 *    nigdzie wpisywac. Bez znacznikow pokazuje nazwe pliku.
 *    Utwory sa tasowane: zaden nie wraca, dopoki nie zagraja wszystkie. Kazdy plik
 *    jest sprawdzany przed wczytaniem (nazwa, rozmiar, czy w srodku jest MP3), a
 *    powod pominiecia trafia do logu. Pusty albo brakujacy folder: zwykle radio z gry.
 *    Gracz moze wylaczyc muzyke tylko u siebie, wybor jest zapamietany.
 *
 *  WYMAGANIA
 *    AMX Mod X 1.9 lub nowszy, modul nvault
 *
 *  KOMENDY
 *    say /roundsound, /muzyka    gracz: wlacza i wylacza muzyke u siebie
 *    say /utwor, /last           gracz: tytul ostatniego utworu
 *    say /utwory, /tracks       gracz: menu z lista, wybrany utwor slyszy tylko on
 *    amx_rs_lista                 admin (ADMIN_CFG): lista wczytanych plikow
 *    amx_rs_test <numer>         admin (ADMIN_CFG): odtwarza plik tylko jemu
 *
 *  CVARY
 *    klasyk_rs 1        0 = wylaczone, 1 = wlaczone
 *    klasyk_rs_block_radio 1    1 = bez "Terrorists Win" i "Counter-Terrorists Win"
 *    klasyk_rs_tytul 1     1 = tytul utworu na czacie po rundzie
 *    klasyk_rs_na_mape 0        ile losowych plikow wczytac na jedna mape z kazdego folderu,
 *                        zeby gracz mniej pobieral; 0 = wszystkie. Wartosc z amxx.cfg
 *                        dziala od drugiej mapy po starcie serwera
 *
 *  INSTALACJA
 *    1. klasykcs_roundsound.amxx do addons/amxmodx/plugins/, wpis w plugins.ini
 *    2. klasykcs_roundsound.txt do addons/amxmodx/data/lang/
 *    3. foldery i pliki MP3 jak wyzej (takze na FastDL), potem zmiana mapy
 *    Podmieniony plik zapisz pod nowa nazwa: gra nie pobiera drugi raz pliku,
 *    ktory gracz juz ma.
 *
 *  HISTORIA
 *    1.1.0  tytuly z MP3, tasowanie, menu utworow, folder dla mapy, losowy zestaw
 *    1.0.0  pierwsza wersja
 *
 *  LICENCJA
 *    GNU GPL v2 lub nowsza
 */

#include <amxmodx>
#include <amxmisc>
#include <nvault>

#pragma semicolon 1

new const PLUGIN[]  = "KlasykCS RoundSound";
new const VERSION[] = "1.2";
new const AUTHOR[]  = "AK-DeVLab";

#define RS_DIR    "sound/klasykcs/rs"
#define RS_SKIP   18        // dlugosc "sound/klasykcs/rs/"
#define MAX_FOUND 128       // tyle plikow wtyczka bierze pod uwage
#define MAX_FILES 40        // tyle najwyzej wczytuje na jedna mape
#define MAX_BYTES 1048576   // 1 MB na plik, zeby wejscie na serwer nie trwalo dlugo
#define MIN_BYTES 4096
#define MAX_PATH  63        // dluzszych sciezek gra nie obsluguje
#define MAX_TITLE 80
#define MENU_TEXT 40

enum { SIDE_TT = 1, SIDE_CT = 2, SIDE_BOTH = 3 };

new g_Path[MAX_FOUND][64];
new g_Title[MAX_FOUND][MAX_TITLE];
new g_Side[MAX_FOUND];
new g_Size[MAX_FOUND];
new bool:g_Played[MAX_FOUND];
new g_Count;
new g_Last = -1;

new bool:g_On[MAX_PLAYERS + 1];
new g_Vault = INVALID_HANDLE;
new cvEnabled, cvBlockRadio, cvShowTitle;

public plugin_precache()
{
	new perMap = get_pcvar_num(create_cvar("klasyk_rs_na_mape", "0", _, "Ile losowych plikow na mape z kazdego folderu, 0 = wszystkie", true, 0.0));
	new map[64];
	get_mapname(map, charsmax(map));

	load_dir("tt", SIDE_TT, perMap);
	load_dir("ct", SIDE_CT, perMap);
	load_dir("oba", SIDE_BOTH, perMap);
	load_dir(map, SIDE_BOTH, perMap);

	new found = g_Count, bytes;
	while (g_Count > MAX_FILES) drop_file(random(g_Count));
	if (found > g_Count) log_amx("Limit of %d files per map: %d chosen at random from %d", MAX_FILES, g_Count, found);

	for (new i = 0; i < g_Count; i++)
	{
		precache_generic(g_Path[i]);
		read_title(i);
		bytes += g_Size[i];
	}
	log_amx("Loaded %d files, %d KB for each player to download", g_Count, bytes / 1024);
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	register_dictionary("klasykcs_roundsound.txt");
	create_cvar("klasykcs_roundsound_version", VERSION, FCVAR_SERVER | FCVAR_SPONLY);

	cvEnabled    = create_cvar("klasyk_rs", "1", _, "Muzyka na koniec rundy: 0 = nie, 1 = tak", true, 0.0, true, 1.0);
	cvBlockRadio = create_cvar("klasyk_rs_block_radio", "1", _, "Blokada radia o wygranej: 0 = nie, 1 = tak", true, 0.0, true, 1.0);
	cvShowTitle  = create_cvar("klasyk_rs_tytul", "1", _, "Tytul utworu na czacie: 0 = nie, 1 = tak", true, 0.0, true, 1.0);

	g_Vault = nvault_open("klasykcs_rs");

	register_message(get_user_msgid("SendAudio"), "msg_SendAudio");

	register_clcmd("say /dzwieki", "cmd_Toggle");
	register_clcmd("say_team /dzwieki", "cmd_Toggle");
	register_clcmd("say /roundsound", "cmd_Toggle");
	register_clcmd("say_team /roundsound", "cmd_Toggle");
	register_clcmd("say /muzyka", "cmd_Toggle");
	register_clcmd("say_team /muzyka", "cmd_Toggle");
	register_clcmd("say /utwor", "cmd_Last");
	register_clcmd("say_team /utwor", "cmd_Last");
	register_clcmd("say /last", "cmd_Last");
	register_clcmd("say_team /last", "cmd_Last");

	register_clcmd("say /utwory", "cmd_Menu");
	register_clcmd("say_team /utwory", "cmd_Menu");
	register_clcmd("say /tracks", "cmd_Menu");
	register_clcmd("say_team /tracks", "cmd_Menu");

	register_concmd("amx_rs_lista", "cmd_List", ADMIN_CFG, "- lista wczytanych plikow");
	register_concmd("amx_rs_test", "cmd_Test", ADMIN_CFG, "<numer> - odtwarza plik tylko Tobie");
}

public plugin_end()
{
	if (g_Vault != INVALID_HANDLE) nvault_close(g_Vault);
}

// --- wczytywanie plikow -----------------------------------------------------

load_dir(const name[], side, limit)
{
	new dir[96], file[128], FileType:type, first = g_Count;
	formatex(dir, charsmax(dir), "%s/%s", RS_DIR, name);

	// open_dir zwraca od razu pierwszy wpis
	new handle = open_dir(dir, file, charsmax(file), type);
	if (!handle) return;

	do
	{
		if (type == FileType_File) add_file(dir, file, side);
	}
	while (next_file(handle, file, charsmax(file), type));

	close_dir(handle);

	if (limit > 0)
		while (g_Count - first > limit) drop_file(first + random(g_Count - first));
}

// ostatni plik wchodzi na miejsce usunietego
drop_file(i)
{
	g_Count--;
	g_Path[i] = g_Path[g_Count];
	g_Side[i] = g_Side[g_Count];
	g_Size[i] = g_Size[g_Count];
}

add_file(const dir[], const file[], side)
{
	new len = strlen(file);
	if (len < 5 || !equali(file[len - 4], ".mp3"))
	{
		if (!equali(file, "czytaj.txt")) log_amx("Skipped %s/%s: not an .mp3 file", dir, file);
		return;
	}

	for (new i = 0; i < len; i++)
	{
		if (!is_safe_char(file[i]))
		{
			log_amx("Skipped %s/%s: only a-z, 0-9, - and _ are allowed in the file name", dir, file);
			return;
		}
	}

	new path[256];
	new plen = formatex(path, charsmax(path), "%s/%s", dir, file);
	if (plen > MAX_PATH)
	{
		log_amx("Skipped %s: file name is too long", path);
		return;
	}

	new size = filesize(path);
	if (size < MIN_BYTES || size > MAX_BYTES)
	{
		log_amx("Skipped %s: %d KB, allowed size is 4 to 1024 KB", path, size / 1024);
		return;
	}

	if (!is_mp3(path))
	{
		log_amx("Skipped %s: the content is not MP3", path);
		return;
	}

	if (g_Count >= MAX_FOUND)
	{
		log_amx("Skipped %s: limit of %d files reached", path, MAX_FOUND);
		return;
	}

	copy(g_Path[g_Count], charsmax(g_Path[]), path);
	g_Side[g_Count] = side;
	g_Size[g_Count] = size;
	g_Count++;
}

bool:is_safe_char(c)
{
	return ('a' <= c <= 'z') || ('A' <= c <= 'Z') || ('0' <= c <= '9') || c == '-' || c == '_' || c == '.';
}

// MP3 zaczyna sie od znacznika ID3 albo od ramki 0xFF 0xEx/0xFx
bool:is_mp3(const path[])
{
	new f = fopen(path, "rb");
	if (!f) return false;

	new a = fgetc(f) & 0xFF, b = fgetc(f) & 0xFF, c = fgetc(f) & 0xFF;
	fclose(f);

	return (a == 'I' && b == 'D' && c == '3') || (a == 0xFF && (b & 0xE0) == 0xE0);
}

// --- tytuly z MP3 (ID3) -----------------------------------------------------

read_title(i)
{
	new title[MAX_TITLE], artist[MAX_TITLE];
	new f = fopen(g_Path[i], "rb");
	if (f)
	{
		if (!read_id3v2(f, g_Size[i], title, artist)) read_id3v1(f, title, artist);
		fclose(f);
	}

	// za dlugi zapis: sam tytul jest wazniejszy niz uciety
	if (title[0] && artist[0] && strlen(artist) + strlen(title) + 3 < MAX_TITLE) formatex(g_Title[i], charsmax(g_Title[]), "%s - %s", artist, title);
	else if (title[0]) copy(g_Title[i], charsmax(g_Title[]), title);
	else title_from_path(i);
}

// "sound/klasykcs/rs/tt/moj_utwor.mp3" -> "moj utwor"
title_from_path(i)
{
	new from = RS_SKIP, n;
	for (new k = RS_SKIP; g_Path[i][k]; k++)
		if (g_Path[i][k] == '/') from = k + 1;

	for (new k = from; g_Path[i][k] && n < MAX_TITLE - 1; k++)
		g_Title[i][n++] = g_Path[i][k] == '_' || g_Path[i][k] == '-' ? ' ' : g_Path[i][k];
	g_Title[i][max(n - 4, 0)] = 0;    // bez ".mp3"
}

// wersje 2.3 i 2.4; zwraca true, gdy znalazl tytul
bool:read_id3v2(f, fileSize, title[], artist[])
{
	if (read_byte(f) != 'I' || read_byte(f) != 'D' || read_byte(f) != '3') return false;

	new version = read_byte(f);
	read_byte(f);
	new flags = read_byte(f);
	new left = min(read_size(f, true), fileSize);
	if ((version != 3 && version != 4) || flags & 0xC0) return false;

	new id[4], size;
	while (left > 10)
	{
		for (new k = 0; k < 4; k++) id[k] = read_byte(f);
		if (!id[0]) break;

		size = read_size(f, version == 4);
		read_byte(f);
		read_byte(f);
		left -= 10 + size;
		if (size <= 0 || left < 0) break;

		if (id[0] == 'T' && id[1] == 'I' && id[2] == 'T' && id[3] == '2') read_text(f, size, title);
		else if (id[0] == 'T' && id[1] == 'P' && id[2] == 'E' && id[3] == '1') read_text(f, size, artist);
		else fseek(f, size, SEEK_CUR);

		if (title[0] && artist[0]) break;
	}
	return title[0] != 0;
}

// starszy zapis: ostatnie 128 bajtow pliku
read_id3v1(f, title[], artist[])
{
	fseek(f, -128, SEEK_END);
	if (read_byte(f) != 'T' || read_byte(f) != 'A' || read_byte(f) != 'G') return;

	read_latin(f, 30, title);
	read_latin(f, 30, artist);
}

read_byte(f) return fgetc(f) & 0xFF;

read_size(f, bool:sevenBit)
{
	new size;
	for (new k = 0; k < 4; k++) size = sevenBit ? (size << 7) | (read_byte(f) & 0x7F) : (size << 8) | read_byte(f);
	return size;
}

// ramka tekstowa: pierwszy bajt mowi, jak zapisane sa litery
read_text(f, size, out[])
{
	new encoding = read_byte(f);
	size--;

	if (encoding == 0) read_latin(f, size, out);
	else if (encoding == 3) read_utf8(f, size, out);
	else read_utf16(f, size, out, encoding == 2);
}

read_latin(f, size, out[])
{
	new n, bool:end;
	while (size-- > 0)
	{
		new c = read_byte(f);
		if (!c) end = true;
		if (!end) n = put_char(out, n, from_cp1250(c));
	}
	finish_text(out, n);
}

read_utf8(f, size, out[])
{
	new n, bool:end;
	while (size-- > 0)
	{
		new c = read_byte(f), more;
		if (!c) end = true;

		if (c >= 0xF0) { c &= 0x07; more = 3; }
		else if (c >= 0xE0) { c &= 0x0F; more = 2; }
		else if (c >= 0xC0) { c &= 0x1F; more = 1; }
		while (more-- > 0 && size-- > 0) c = (c << 6) | (read_byte(f) & 0x3F);

		if (!end) n = put_char(out, n, c);
	}
	finish_text(out, n);
}

read_utf16(f, size, out[], bool:bigEndian)
{
	new n, bool:end;
	while (size > 1)
	{
		new a = read_byte(f), b = read_byte(f);
		size -= 2;

		new c = bigEndian ? (a << 8) | b : (b << 8) | a;
		if (c == 0xFFFE) bigEndian = !bigEndian;
		if (!c) end = true;
		if (!end && c != 0xFFFE && c != 0xFEFF && !(0xD800 <= c <= 0xDFFF)) n = put_char(out, n, c);
	}
	if (size) read_byte(f);
	finish_text(out, n);
}

// dopisuje znak jako UTF-8, bez znakow sterujacych (tez kolorow czatu) i bez '%'
put_char(out[], n, c)
{
	if (c < 32 || c == 127 || c == '%' || n > MAX_TITLE - 5) return n;

	if (c < 0x80) out[n++] = c;
	else if (c < 0x800)
	{
		out[n++] = 0xC0 | (c >> 6);
		out[n++] = 0x80 | (c & 0x3F);
	}
	else if (c < 0x10000)
	{
		out[n++] = 0xE0 | (c >> 12);
		out[n++] = 0x80 | ((c >> 6) & 0x3F);
		out[n++] = 0x80 | (c & 0x3F);
	}
	return n;
}

finish_text(out[], n)
{
	out[n] = 0;
	trim(out);
}

// polskie litery ze starych programow (Windows-1250), reszta jak w ISO-8859-1
from_cp1250(c)
{
	static const from[] = { 0xA5, 0xC6, 0xCA, 0xA3, 0xD1, 0x8C, 0x8F, 0xAF, 0xB9, 0xE6, 0xEA, 0xB3, 0xF1, 0x9C, 0x9F, 0xBF };
	static const to[] = { 0x104, 0x106, 0x118, 0x141, 0x143, 0x15A, 0x179, 0x17B, 0x105, 0x107, 0x119, 0x142, 0x144, 0x15B, 0x17A, 0x17C };

	if (c < 0x80) return c;
	for (new i = 0; i < sizeof from; i++)
		if (from[i] == c) return to[i];
	return c < 0xA0 ? '?' : c;
}

// --- gracze -----------------------------------------------------------------

public client_connect(id)
{
	g_On[id] = true;
}

public client_authorized(id)
{
	if (g_Vault == INVALID_HANDLE || is_user_bot(id) || is_user_hltv(id)) return;

	new key[40], val[4], ts;
	player_key(id, key, charsmax(key));
	if (nvault_lookup(g_Vault, key, val, charsmax(val), ts)) g_On[id] = val[0] != '0';
}

// bez wlasnego SteamID (np. STEAM_ID_LAN) gracz jest zapamietany po nicku
player_key(id, key[], len)
{
	get_user_authid(id, key, len);
	if ((equal(key, "STEAM_", 6) || equal(key, "VALVE_", 6)) && contain(key, "_ID_") == -1) return;

	new name[32];
	get_user_name(id, name, charsmax(name));
	formatex(key, len, "#%s", name);
}

public cmd_Toggle(id)
{
	g_On[id] = !g_On[id];
	if (g_Vault != INVALID_HANDLE)
	{
		new key[40];
		player_key(id, key, charsmax(key));
		nvault_set(g_Vault, key, g_On[id] ? "1" : "0");
	}
	if (!g_On[id]) client_cmd(id, "mp3 stop");
	client_print_color(id, print_team_default, "%L", id, g_On[id] ? "RS_ON" : "RS_OFF");
	return PLUGIN_HANDLED;
}

public cmd_Last(id)
{
	if (g_Last == -1) client_print_color(id, print_team_default, "%L", id, "RS_NOTHING_YET");
	else client_print_color(id, print_team_default, "%L", id, "RS_LAST", g_Title[g_Last]);
	return PLUGIN_HANDLED;
}

public cmd_Menu(id)
{
	if (g_Count) show_tracks(id, 0);
	else client_print_color(id, print_team_default, "%L", id, "RS_NO_FILES");
	return PLUGIN_HANDLED;
}

show_tracks(id, page)
{
	new text[64], len;
	formatex(text, charsmax(text), "%L", id, "RS_MENU_TITLE");
	new menu = menu_create(text, "menu_Tracks");

	for (new i = 0; i < g_Count; i++)
	{
		// gra pokazuje najwyzej 512 bajtow menu; ciecie nie moze rozdzielic polskiej litery
		len = copy(text, MENU_TEXT, g_Title[i]);
		if (g_Title[i][len])
		{
			while (len && (g_Title[i][len] & 0xC0) == 0x80) len--;
			text[len] = 0;
		}
		menu_additem(menu, text);
	}

	formatex(text, charsmax(text), "%L", id, "RS_MENU_BACK");
	menu_setprop(menu, MPROP_BACKNAME, text);
	formatex(text, charsmax(text), "%L", id, "RS_MENU_NEXT");
	menu_setprop(menu, MPROP_NEXTNAME, text);
	formatex(text, charsmax(text), "%L", id, "RS_MENU_EXIT");
	menu_setprop(menu, MPROP_EXITNAME, text);
	menu_display(id, menu, page);
}

public menu_Tracks(id, menu, item)
{
	menu_destroy(menu);
	if (item < 0 || item >= g_Count || !is_user_connected(id)) return PLUGIN_HANDLED;

	client_cmd(id, "mp3 play ^"%s^"", g_Path[item]);
	show_tracks(id, item / 7);
	return PLUGIN_HANDLED;
}

public cmd_List(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;

	new const sides[][] = { "", "TT", "CT", "TT + CT" };
	console_print(id, "%L", id, "RS_LIST_HEAD", g_Count);
	for (new i = 0; i < g_Count; i++)
		console_print(id, "%2d. [%s] %s (%s)", i + 1, sides[g_Side[i]], g_Path[i][RS_SKIP], g_Title[i]);
	console_print(id, "%L", id, "RS_LIST_FOOT");
	return PLUGIN_HANDLED;
}

public cmd_Test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 2) || !id) return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));
	new n = str_to_num(arg) - 1;
	if (n < 0 || n >= g_Count)
	{
		console_print(id, "%L", id, "RS_BAD_NUMBER", g_Count);
		return PLUGIN_HANDLED;
	}
	client_cmd(id, "mp3 play ^"%s^"", g_Path[n]);
	console_print(id, "%L", id, "RS_PLAYING", g_Title[n]);
	return PLUGIN_HANDLED;
}

// --- koniec rundy -----------------------------------------------------------

// wykrywamy wygrana po komunikacie radia; gdy gra muzyka, radio "Terrorists Win" jest blokowane
public msg_SendAudio(msgid, dest, id)
{
	if (!g_Count || !get_pcvar_num(cvEnabled)) return PLUGIN_CONTINUE;

	new audio[24], side;
	get_msg_arg_string(2, audio, charsmax(audio));

	if (equal(audio, "%!MRAD_terwin")) side = SIDE_TT;
	else if (equal(audio, "%!MRAD_ctwin")) side = SIDE_CT;
	else return PLUGIN_CONTINUE;

	// komunikat moze przyjsc osobno do kazdego gracza - grajmy raz na runde
	static Float:lastPlay;
	new Float:now = get_gametime();
	if (now < lastPlay || now - lastPlay > 1.0)
	{
		new pick = pick_file(side);
		if (pick == -1) return PLUGIN_CONTINUE;

		lastPlay = now;
		g_Last = pick;
		new bool:showTitle = get_pcvar_num(cvShowTitle) != 0;
		for (new i = 1; i <= MaxClients; i++)
		{
			if (!is_user_connected(i) || is_user_bot(i) || !g_On[i]) continue;
			client_cmd(i, "mp3 play ^"%s^"", g_Path[pick]);
			if (showTitle) client_print_color(i, print_team_default, "%L", i, "RS_NOW", g_Title[pick]);
		}
	}

	return get_pcvar_num(cvBlockRadio) ? PLUGIN_HANDLED : PLUGIN_CONTINUE;
}

// losowy plik dla zwyciezcy; zaden nie wraca, dopoki nie zagraja wszystkie z jego puli
pick_file(side)
{
	new list[MAX_FILES], n, last = -1;
	for (new i = 0; i < g_Count; i++)
		if ((g_Side[i] & side) && !g_Played[i]) list[n++] = i;

	if (!n)
	{
		// nowe tasowanie, ale ostatni utwor nie zagra dwa razy z rzedu
		for (new i = 0; i < g_Count; i++)
		{
			if (!(g_Side[i] & side)) continue;
			g_Played[i] = false;
			if (i == g_Last) last = i;
			else list[n++] = i;
		}
		if (!n) return last;    // jedyny plik albo -1, gdy nie ma zadnego
	}

	new pick = list[random(n)];
	g_Played[pick] = true;
	return pick;
}
