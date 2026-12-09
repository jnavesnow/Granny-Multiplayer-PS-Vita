using System;
using System.Net;
using UnityEngine;

// PS Vita networking helpers.
// - Web API: a stock Vita does not trust the game server's Let's Encrypt
//   certificate (ISRG Root X1), so HTTPS requests fail without iTLS-Enso.
//   The server answers the same API over plain HTTP, so the Vita build uses that.
// - Photon: the name server is resolved here with a fallback IP so a failed
//   DNS lookup on the console cannot block multiplayer.
public static class VitaNet
{
	private const string GameHost = "kiskofa2006.serv00.net";

	// ns.exitgames.com -> nameserver.trafficmanager.net -> ns-us.exitgames.com (2026-12-08).
	private static readonly string[] NameServerFallbackIps = new string[1] { "216.120.180.53" };

	private static string cachedNameServer;

	public static bool Active
	{
		get { return Application.platform == RuntimePlatform.PSP2; }
	}

	// Turns on the Vita socket workarounds (Plugins/VitaSockets.dll) before any
	// scene code or Photon opens a socket. Photon3Unity3D.dll is patched to use them.
	[RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.BeforeSceneLoad)]
	private static void EnableSockets()
	{
		if (!Active)
		{
			return;
		}
		VitaSockets.Enabled = true;
		VitaSockets.Log = VitaNetLog.Write;
		// Photon's PingMono fails on the Vita; region pings use VitaPing instead.
		PhotonHandler.PingImplementation = typeof(VitaPing);
	}

	public static string Url(string url)
	{
		if (!Active || string.IsNullOrEmpty(url))
		{
			return url;
		}
		const string secure = "https://" + GameHost;
		if (url.StartsWith(secure, StringComparison.OrdinalIgnoreCase))
		{
			return "http://" + url.Substring("https://".Length);
		}
		return url;
	}

	public static string NameServerHost(string host)
	{
		if (!Active)
		{
			return host;
		}
		if (cachedNameServer != null)
		{
			return cachedNameServer;
		}
		string result = NameServerFallbackIps[0];
		try
		{
			IPAddress[] addresses = Dns.GetHostAddresses(host);
			for (int i = 0; i < addresses.Length; i++)
			{
				if (addresses[i].AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork)
				{
					result = addresses[i].ToString();
					break;
				}
			}
			VitaNetLog.Write("dns " + host + " -> " + result + " (" + addresses.Length + " addresses)");
		}
		catch (Exception ex)
		{
			VitaNetLog.Write("dns " + host + " FAILED (" + ex.GetType().Name + ": " + ex.Message + "), using " + result);
		}
		cachedNameServer = result;
		return result;
	}
}
