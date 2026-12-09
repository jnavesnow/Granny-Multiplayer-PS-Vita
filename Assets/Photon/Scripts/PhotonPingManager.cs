using System;
using System.Collections;
using System.Diagnostics;
using System.Net;
using ExitGames.Client.Photon;
using UnityEngine;

public class PhotonPingManager
{
	public bool UseNative;

	public static int Attempts = 5;

	public static bool IgnoreInitialAttempt = true;

	public static int MaxMilliseconsPerPing = 800;

	private int PingsRunning;

	public Region BestRegion
	{
		get
		{
			Region result = null;
			int num = int.MaxValue;
			foreach (Region availableRegion in PhotonNetwork.networkingPeer.AvailableRegions)
			{
				UnityEngine.Debug.Log("BestRegion checks region: " + availableRegion);
				if (availableRegion.Ping != 0 && availableRegion.Ping < num)
				{
					num = availableRegion.Ping;
					result = availableRegion;
				}
			}
			return result;
		}
	}

	public bool Done => PingsRunning == 0;

	public IEnumerator PingSocket(Region region)
	{
		region.Ping = Attempts * MaxMilliseconsPerPing;
		PingsRunning++;
		PhotonPing ping;
		if (!(PhotonHandler.PingImplementation == typeof(PingNativeDynamic)))
		{
			ping = ((!(PhotonHandler.PingImplementation == typeof(PingMono))) ? ((PhotonPing)Activator.CreateInstance(PhotonHandler.PingImplementation)) : new PingMono());
		}
		else
		{
			UnityEngine.Debug.Log("Using constructor for new PingNativeDynamic()");
			ping = new PingNativeDynamic();
		}
		float rttSum = 0f;
		int replyCount = 0;
		string cleanIpOfRegion = region.HostAndPort;
		int num = cleanIpOfRegion.LastIndexOf(':');
		if (num > 1)
		{
			cleanIpOfRegion = cleanIpOfRegion.Substring(0, num);
		}
		cleanIpOfRegion = ResolveHost(cleanIpOfRegion);
		for (int i = 0; i < Attempts; i++)
		{
			bool overtime = false;
			Stopwatch sw = new Stopwatch();
			sw.Start();
			try
			{
				ping.StartPing(cleanIpOfRegion);
			}
			catch (Exception ex)
			{
				// Was "PingsRunning--; break;", which decremented twice (again after the
				// loop): the counter went negative, Done never became true and the
				// connection hung at ConnectedToNameServer.
				UnityEngine.Debug.Log("catched: " + ex);
				VitaNetLog.Write("ping " + region.Code + " failed: " + ex.GetType().Name + ": " + ex.Message);
				break;
			}
			while (!ping.Done())
			{
				if (sw.ElapsedMilliseconds >= MaxMilliseconsPerPing)
				{
					overtime = true;
					break;
				}
				yield return 0;
			}
			int num2 = (int)sw.ElapsedMilliseconds;
			if ((!IgnoreInitialAttempt || i != 0) && ping.Successful && !overtime)
			{
				rttSum += (float)num2;
				replyCount++;
				region.Ping = (int)(rttSum / (float)replyCount);
			}
			yield return new WaitForSeconds(0.1f);
		}
		PingsRunning--;
		yield return null;
	}

	public static string ResolveHost(string hostName)
	{
		try
		{
			IPAddress[] hostAddresses = Dns.GetHostAddresses(hostName);
			if (hostAddresses.Length == 1)
			{
				return hostAddresses[0].ToString();
			}
			foreach (IPAddress iPAddress in hostAddresses)
			{
				if (iPAddress != null)
				{
					string text = iPAddress.ToString();
					if (text.IndexOf('.') >= 0)
					{
						return text;
					}
				}
			}
		}
		catch (Exception ex)
		{
			UnityEngine.Debug.Log("Exception caught! " + ex.Source + " Message: " + ex.Message);
		}
		return string.Empty;
	}
}
