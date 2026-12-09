using System;
using System.Net;
using System.Net.Sockets;
using ExitGames.Client.Photon;

// Region ping for the PS Vita. Photon's PingMono (inside Photon3Unity3D.dll) uses a
// UDP socket the Vita socket layer rejects, and its exception left "best region"
// waiting forever. This version is non-blocking, never throws, and simply reports
// "no reply" on any socket error so region selection can fall back.
public class VitaPing : PhotonPing
{
	private Socket sock;

	private EndPoint target;

	public override bool StartPing(string ip)
	{
		Init();
		try
		{
			if (sock == null)
			{
				sock = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
				sock.Blocking = false;
			}
			target = new IPEndPoint(IPAddress.Parse(ip), 5055);
			PingBytes[PingBytes.Length - 1] = PingId;
			sock.SendTo(PingBytes, target);
			PingBytes[PingBytes.Length - 1] = (byte)(PingId - 1);
		}
		catch (Exception ex)
		{
			VitaNetLog.Write("ping " + ip + " start failed: " + ex.GetType().Name + ": " + ex.Message);
			Close();
		}
		return false;
	}

	public override bool Done()
	{
		if (GotResult || sock == null)
		{
			return true;
		}
		try
		{
			if (!sock.Poll(0, SelectMode.SelectRead))
			{
				return false;
			}
			EndPoint from = new IPEndPoint(IPAddress.Any, 0);
			int num = sock.ReceiveFrom(PingBytes, ref from);
			Successful = num == PingBytes.Length && PingBytes[PingBytes.Length - 1] == PingId;
			GotResult = true;
			return true;
		}
		catch (SocketException ex)
		{
			if (ex.SocketErrorCode == SocketError.WouldBlock || ex.SocketErrorCode == SocketError.TryAgain)
			{
				return false;
			}
			VitaNetLog.Write("ping receive failed: " + ex.SocketErrorCode);
			Close();
			return true;
		}
		catch (Exception ex2)
		{
			VitaNetLog.Write("ping receive failed: " + ex2.GetType().Name + ": " + ex2.Message);
			Close();
			return true;
		}
	}

	public override void Dispose()
	{
		Close();
	}

	private void Close()
	{
		try
		{
			if (sock != null)
			{
				sock.Close();
			}
		}
		catch
		{
		}
		sock = null;
	}
}
