/*
 * KlasykCS.pl - Okno powitalne
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Zamienia domyslne okno MOTD na powitanie z nickiem gracza, jego ranga,
 * mapa DD2 z aktualnymi wladcami stref i rekordem do pobicia.
 *
 * Dane czyta z nvault pluginow klasykcs_dd2 i klasykcs_rangi, niczego w nich nie zapisuje.
 * Klient gry przyjmuje najwyzej 1535 bajtow okna. Gdy cos pojdzie nie tak, gracz
 * dostaje zwykly motd.txt.
 *
 * Komendy: /start, /witaj - pokazuje okno ponownie
 * Cvary: klasyk_powitanie (0/1), klasyk_powitanie_tlo (adres grafiki)
 *
 * Wymaga: AMX Mod X 1.10, modul nvault
 */

#include <amxmodx>
#include <nvault>

#define PLUGIN  "KlasykCS Powitanie"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define MAX_HTML  1535
#define ZONES     8
#define RECORDS   7

// opcjonalne - bez pluginu rang okno pomija wiersz z ranga
native klasyk_get_rank_name(id, output[], len);
native klasyk_get_points(id);

// kolejnosc stref, rekordow i progi jak w klasykcs_dd2.sma i klasykcs_rangi.sma
new const g_ZoneName[ZONES][] = {
	"Long A", "Bombsite A", "Short A", "Mid", "Bombsite B", "Tunele", "T Spawn", "CT Spawn"
};

// srodek podpisu na grafice tla, w procentach okna
new const g_ZonePos[ZONES][2] = {
	{ 76, 11 }, { 60, 17 }, { 65, 35 }, { 77, 50 }, { 60, 81 }, { 74, 72 }, { 92, 76 }, { 62, 59 }
};

new const g_RecName[RECORDS][] = {
	"najszybszy plant", "najszybszy ace", "seria fragów", "fragi w rundzie",
	"największy clutch", "najdalszy frag", "HS z rzędu"
};

new const g_RankPoints[] = {
	0, 50, 120, 220, 350,
	520, 730, 1000, 1350, 1800,
	2400, 3100, 4000, 5200, 6700,
	8500, 11000
};

new bool:g_Sent[MAX_PLAYERS + 1];
new g_VaultZ = INVALID_HANDLE, g_VaultR = INVALID_HANDLE;
new cvOn, cvBg;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvOn = register_cvar("klasyk_powitanie", "1");
	cvBg = register_cvar("klasyk_powitanie_tlo", "http://klasykcs.pl.ak-devlab.xaa.pl/motd.jpg");

	register_message(get_user_msgid("MOTD"), "msg_Motd");

	register_clcmd("say /start", "cmd_Welcome");
	register_clcmd("say /witaj", "cmd_Welcome");
}

public plugin_cfg()
{
	// nvault oddaje ten sam uchwyt co w klasykcs_dd2, wiec nie wolno go tu zamykac
	g_VaultZ = nvault_open("klasykcs_strefy");
	g_VaultR = nvault_open("klasykcs_rekordy");
}

public plugin_natives()
{
	set_native_filter("native_filter");
}

public native_filter(const name[], index, trap)
{
	if (equal(name, "klasyk_get_rank_name") || equal(name, "klasyk_get_points")) return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public client_connect(id)
{
	g_Sent[id] = false;
}

// okno z gry przychodzi w kawalkach (1 = ostatni); lapiemy tylko pierwsze po wejsciu
public msg_Motd(msgid, dest, id)
{
	if (id < 1 || id > MaxClients || g_Sent[id] || !get_pcvar_num(cvOn)) return PLUGIN_CONTINUE;
	if (is_user_bot(id) || is_user_hltv(id)) return PLUGIN_CONTINUE;

	if (get_msg_arg_int(1) != 1) return PLUGIN_HANDLED;

	g_Sent[id] = true;
	show_welcome(id);
	return PLUGIN_HANDLED;
}

public cmd_Welcome(id)
{
	show_welcome(id);
	return PLUGIN_HANDLED;
}

show_welcome(id)
{
	new html[MAX_HTML + 1];
	build_welcome(id, html, charsmax(html));
	// klient ucina naglowek po ok. 30 bajtach, a hostname jest dluzszy
	show_motd(id, html, "KlasykCS.pl - Only DD2");
}

build_welcome(id, html[], maxlen)
{
	new bg[96], nick[32], name[32], len;
	get_pcvar_string(cvBg, bg, charsmax(bg));
	get_user_name(id, name, charsmax(name));
	clean_name(name, nick, charsmax(nick), 18);

	// przegladarka w kliencie gry jest bardzo stara: bez vw, calc, flex i bez rozmiaru tla w skrocie "background"
	len = formatex(html, maxlen, "<html><meta charset=utf-8><style>html,body{height:100%%;margin:0;overflow:hidden}body{background:#14130f url(%s) no-repeat;background-size:100%% 100%%;color:#f3ecdc;font-family:Verdana}", bg);
	len += formatex(html[len], maxlen - len, "p,i{position:absolute;margin:0;font-style:normal;text-shadow:0 0 5px #000,0 0 2px #000}p{left:4%%}b{color:#f4b83f}i{width:16%%;margin:-1em -8%%;text-align:center;font-size:.7em}i b{display:block;font-size:1.15em}</style><body>");

	new points = -1, rank[32];
	if (is_user_authorized(id) && klasyk_get_rank_name(id, rank, charsmax(rank))) points = klasyk_get_points(id);

	len += formatex(html[len], maxlen - len, "<p style=top:21%%>%s<br><b style=font-size:1.7em>%s</b>", points > 0 ? "Witaj ponownie," : "Witaj na DD2,", nick);

	if (points >= 0)
	{
		len += formatex(html[len], maxlen - len, "<p style=top:41%%>Stopień: <b>%s</b><br>", rank);
		new next = next_rank(points);
		if (next) len += formatex(html[len], maxlen - len, "Do awansu: %d pkt", next - points);
		else len += formatex(html[len], maxlen - len, "Najwyższy na serwerze");
	}

	len += record_line(html[len], maxlen - len);
	len += formatex(html[len], maxlen - len, "<p style=top:79%%>Najwięcej fragów w strefie<br>w tym tygodniu = strefa Twoja<br><b>/menu /strefy /rekordy</b></p>");

	new key[64], leadKey[64], leadName[32], week = current_week();
	build_key(id, key, charsmax(key));
	for (new z = 0; z < ZONES; z++)
	{
		len += formatex(html[len], maxlen - len, "<i style=left:%d%%;top:%d%%>%s<b", g_ZonePos[z][0], g_ZonePos[z][1], g_ZoneName[z]);

		if (!read_owner(week, z, leadKey, leadName))
			len += formatex(html[len], maxlen - len, " style=color:#9f9>wolna</b></i>");
		else if (equal(leadKey, key))
			len += formatex(html[len], maxlen - len, " style=color:#fff>TWOJA</b></i>");
		else
		{
			clean_name(leadName, nick, charsmax(nick), 12);
			len += formatex(html[len], maxlen - len, ">%s</b></i>", nick);
		}
	}
	// wielkosc liter wedlug szerokosci okna
	len += formatex(html[len], maxlen - len, "<script>var d=document.body;d.style.fontSize=d.clientWidth/50+'px'</script>");
	return len;
}

// losowy rekord z ksiegi albo zacheta, gdy ksiega jest pusta
record_line(out[], maxlen)
{
	new vkey[8], data[160], ts, list[RECORDS], n;
	if (g_VaultR != INVALID_HANDLE)
	{
		for (new r = 0; r < RECORDS; r++)
		{
			formatex(vkey, charsmax(vkey), "R%d", r);
			if (nvault_lookup(g_VaultR, vkey, data, charsmax(data), ts)) list[n++] = r;
		}
	}
	if (!n) return formatex(out, maxlen, "<p style=top:60%%>Księga rekordów jest pusta.<br><b>Wpisz się pierwszy</b>");

	new r = list[random(n)], num[12], key[64], name[32], nick[32], txt[24];
	formatex(vkey, charsmax(vkey), "R%d", r);
	nvault_lookup(g_VaultR, vkey, data, charsmax(data), ts);
	parse(data, num, charsmax(num), key, charsmax(key), name, charsmax(name));
	clean_name(name, nick, charsmax(nick), 12);
	format_rec(r, str_to_num(num), txt, charsmax(txt));
	return formatex(out, maxlen, "<p style=top:60%%>Pobij rekord: %s<br><b>%s</b>, %s", g_RecName[r], txt, nick);
}

format_rec(r, value, out[], len)
{
	switch (r)
	{
		case 0, 1: formatex(out, len, "%d,%d s", value / 10, value % 10);
		case 4: formatex(out, len, "1v%d", value);
		case 5: formatex(out, len, "%d,%d m", value / 100, (value % 100) / 10);
		default: num_to_str(value, out, len);
	}
}

// wladca z tego tygodnia, a gdy nikt nie ma minimum fragow - z poprzedniego
bool:read_owner(week, z, key[64], name[32])
{
	if (g_VaultZ == INVALID_HANDLE) return false;

	new minKills = max(get_cvar_num("klasyk_dd2_title_min"), 1);
	new vkey[32], data[160], num[12], ts;
	for (new w = week; w >= week - 1; w--)
	{
		formatex(vkey, charsmax(vkey), "L%d:%d", w, z);
		if (!nvault_lookup(g_VaultZ, vkey, data, charsmax(data), ts)) continue;
		parse(data, num, charsmax(num), key, charsmax(key), name, charsmax(name));
		if (str_to_num(num) >= minKills) return true;
	}
	return false;
}

current_week()
{
	return (get_systime() + 3600 - 345600) / 604800;
}

next_rank(points)
{
	for (new i = 1; i < sizeof g_RankPoints; i++)
		if (points < g_RankPoints[i]) return g_RankPoints[i];
	return 0;
}

// taki sam klucz gracza jak w klasykcs_dd2
build_key(id, key[], len)
{
	get_user_authid(id, key, len);
	if (!key[0] || containi(key, "_ID_LAN") != -1 || containi(key, "PENDING") != -1 || containi(key, "UNKNOWN") != -1)
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		formatex(key, len, "#%s", name);
	}
}

// skraca nick do maxChars znakow (UTF-8, najwyzej 2 bajty na znak srednio) i usuwa znaki HTML
clean_name(const src[], dst[], len, maxChars)
{
	new i, o, chars, bytes, limit = min(len, maxChars * 2);
	while (src[i] && chars < maxChars)
	{
		bytes = max(get_char_bytes(src[i]), 1);
		if (o + bytes > limit) break;
		while (bytes-- > 0 && src[i])
		{
			switch (src[i])
			{
				case '<': dst[o++] = '(';
				case '>': dst[o++] = ')';
				case '&': dst[o++] = '+';
				default: dst[o++] = src[i];
			}
			i++;
		}
		chars++;
	}
	dst[o] = 0;
}
