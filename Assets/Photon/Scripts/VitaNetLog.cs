using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Net.Sockets;
using System.Threading;
using UnityEngine;
using UnityEngine.Networking;

// Vita-only network diagnostics. Writes ux0:data/GRMP00001/net_log.txt and keeps
// a short summary that the "Not connected" window shows, so a failure on real
// hardware can be read off the screen without a debugger.
public class VitaNetLog : MonoBehaviour
{
	private static string path;

	private static readonly List<string> recent = new List<string>();

	public static string httpResult = "testing...";

	public static string tcpResult = "testing...";

	public static string lastPhotonError = "none";

	[RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]
	private static void Boot()
	{
		if (!VitaNet.Active)
		{
			return;
		}
		GameObject go = new GameObject("VitaNetLog");
		DontDestroyOnLoad(go);
		go.AddComponent<VitaNetLog>();
	}

	public static void Write(string line)
	{
		if (!VitaNet.Active)
		{
			Debug.Log("[net] " + line);
			return;
		}
		// Time since launch (DateTime.Now does not advance on the Vita).
		long ms = VitaSockets.NowMs;
		string stamped = (ms / 60000).ToString("00") + ":" + (ms / 1000 % 60).ToString("00") + "." + (ms % 1000).ToString("000") + " " + line;
		lock (recent)
		{
			recent.Add(stamped);
			if (recent.Count > 6)
			{
				recent.RemoveAt(0);
			}
		}
		try
		{
			if (path == null)
			{
				Directory.CreateDirectory("ux0:/data/GRMP00001");
				path = "ux0:/data/GRMP00001/net_log.txt";
				File.WriteAllText(path, "Granny co-op Vita network log\n");
			}
			File.AppendAllText(path, stamped + "\n");
		}
		catch
		{
		}
	}

	public static string Summary()
	{
		return "Web: " + httpResult + "\nPhoton port: " + tcpResult + "\nPhoton: " + PhotonNetwork.connectionStateDetailed + " / last error: " + lastPhotonError;
	}

	private float nextHeartbeat;

	// While in a room, a line every 5 s shows whether traffic still flows both ways.
	private void Update()
	{
		if (Time.realtimeSinceStartup < nextHeartbeat || !PhotonNetwork.inRoom || PhotonNetwork.offlineMode)
		{
			return;
		}
		nextHeartbeat = Time.realtimeSinceStartup + 5f;
		try
		{
			NetworkingPeer p = PhotonNetwork.networkingPeer;
			Write("net: out=" + p.BytesOut + " in=" + p.BytesIn + " rtt=" + p.RoundTripTime + " lastRecv=" + (Environment.TickCount - p.TimestampOfLastSocketReceive) + "ms ago players=" + PhotonNetwork.playerList.Length);
		}
		catch (Exception ex)
		{
			Write("net: heartbeat failed " + ex.GetType().Name);
		}
	}

	private IEnumerator Start()
	{
		Write("start, internet reachability=" + Application.internetReachability + ", clocks: now=" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " utc=" + DateTime.UtcNow.ToString("yyyy-MM-dd HH:mm:ss") + " tick=" + Environment.TickCount);
		string ns = VitaNet.NameServerHost("ns.exitgames.com");
		Thread t = new Thread(() => TcpTest(ns, 4533));
		t.IsBackground = true;
		t.Start();
		yield break;
	}

	// Step by step, the same calls a TCP client like Photon's makes, so the log
	// shows exactly which socket call (if any) the console rejects.
	private static void TcpTest(string host, int port)
	{
		string step = "parse";
		Socket s = null;
		try
		{
			System.Net.IPAddress ip = System.Net.IPAddress.Parse(host);
			step = "new Socket";
			s = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp);
			step = "options";
			VitaSockets.SetNoDelay(s, true);
			VitaSockets.SetReceiveTimeout(s, 8000);
			VitaSockets.SetSendTimeout(s, 8000);
			step = "Connect";
			long t0 = VitaSockets.NowMs;
			VitaSockets.Connect(s, ip, port);
			tcpResult = "OK " + host + ":" + port + " in " + (int)(VitaSockets.NowMs - t0) + " ms";
		}
		catch (Exception ex)
		{
			tcpResult = "FAIL at " + step + ": " + ex.GetType().Name + ": " + ex.Message;
		}
		finally
		{
			try { if (s != null) s.Close(); } catch { }
		}
		Write("tcp photon name server: " + tcpResult);
	}

	private void OnConnectedToPhoton()
	{
		Write("photon: connected to " + PhotonNetwork.connectionStateDetailed);
	}

	private void OnConnectedToMaster()
	{
		Write(PhotonNetwork.offlineMode ? "photon: offline mode (Training)" : ("photon: connected to master, region=" + PhotonNetwork.networkingPeer.CloudRegion));
	}

	private void OnJoinedLobby()
	{
		Write("photon: joined lobby");
	}

	private void OnFailedToConnectToPhoton(DisconnectCause cause)
	{
		lastPhotonError = cause.ToString();
		Write("photon: failed to connect: " + cause + " server=" + PhotonNetwork.ServerAddress);
	}

	private void OnConnectionFail(DisconnectCause cause)
	{
		lastPhotonError = cause.ToString();
		Write("photon: connection lost: " + cause);
	}

	private void OnDisconnectedFromPhoton()
	{
		Write("photon: disconnected");
	}
}
