using System;
using System.Collections.Generic;
using System.IO;
using ExitGames.Client.Photon;
using UnityEngine;
using UnityEngine.AI;
using UnityEngine.EventSystems;
using UnityEngine.SceneManagement;

// Co-op layer for Granny (Photon PUN, events only, no PhotonViews).
// Menu scene: lobby panel (Triangle / C key). Host starts -> everyone loads the house
// with the same random seed and the host's settings.
// House scene: every client sends its player state; the host runs Granny's AI and
// broadcasts her state, other clients show her as a puppet.
public class CoopNet : MonoBehaviour
{
	public const string GameVersion = "granny-coop-1";

	private const string AppIdPlaceholder = "PASTE-PHOTON-APPID";

	private const byte EvPlayer = 1;

	private const byte EvGranny = 2;

	private const byte EvStart = 3;

	private const byte EvCaught = 4;

	// Set on the host while Granny is chasing another console's player (read by EnemyAIGranny).
	public static bool GrannyTargetIsRemote;

	private const string HouseScene = "Scene";

	private const string MenuScene = "Menu";

	public static CoopNet Instance;

	// True from the host's Start until this client returns to the menu.
	public static bool InCoopGame;

	private static int pendingSeed;

	private static bool seedPending;

	private bool panelOpen;

	private string status = "";

	private int focus;

	private float navCooldown;

	private string playerName;

	private bool keyboardOpen;

	private readonly List<KeyValuePair<string, Action>> buttons = new List<KeyValuePair<string, Action>>();

	private float nextSend;

	private Transform localPlayer;

	private Transform localCamera;

	private FPSControllerNEW localController;

	private EnemyAIGranny granny;

	private NavMeshAgent grannyAgent;

	private Animation grannyAnim;

	private bool grannyPuppet;

	private Vector3 grannyTargetPos;

	private float grannyTargetYaw;

	private string grannyAnimName = "";

	private readonly Dictionary<int, RemoteAvatar> avatars = new Dictionary<int, RemoteAvatar>();

	private readonly CoopWorld world = new CoopWorld();

	private EnemyEye grannyEye;

	private Transform grannyEyeLocalTarget;

	// 0 = this console's player, otherwise the Photon actor ID Granny is chasing.
	private int grannyTargetId;

	private float nextRetarget;

	private float releaseGrannyAt = -1f;

	private const float headHeight = 0.65f;

	// PC test aid: report our position 2.5 m ahead so the other window can see our avatar.
	private bool testAhead;

	private float nextDebug;

	private string autoTest;

	private bool testCatch;

	private float testCatchAt = -1f;

	private float nextAutoStep;

	private GUIStyle buttonStyle;

	private GUIStyle focusStyle;

	private GUIStyle labelStyle;

	[RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]
	private static void Boot()
	{
		if (Instance != null)
		{
			return;
		}
		GameObject go = new GameObject("CoopNet");
		DontDestroyOnLoad(go);
		Instance = go.AddComponent<CoopNet>();
	}

	private void Awake()
	{
		playerName = PlayerPrefs.GetString("coopName", "");
		if (string.IsNullOrEmpty(playerName))
		{
			playerName = "Player" + UnityEngine.Random.Range(100, 1000);
			PlayerPrefs.SetString("coopName", playerName);
		}
		testAhead = Environment.CommandLine.Contains("-cooptestahead");
		testCatch = Environment.CommandLine.Contains("-cooptestcatch");
		autoTest = Environment.CommandLine.Contains("-cooptesthost") ? "host" : (Environment.CommandLine.Contains("-cooptestjoin") ? "join" : null);
		PhotonNetwork.OnEventCall += OnEvent;
		SceneManager.sceneLoaded += OnSceneLoaded;
	}

	private void OnDestroy()
	{
		PhotonNetwork.OnEventCall -= OnEvent;
		SceneManager.sceneLoaded -= OnSceneLoaded;
	}

	// ---------------------------------------------------------------- connection

	private static string LoadAppId()
	{
		string[] candidates = Application.platform == RuntimePlatform.PSP2
			? new string[] { "ux0:/data/GRMP00001/appid.txt", "app0:/Media/StreamingAssets/appid.txt" }
			: new string[] { Path.Combine(Application.persistentDataPath, "appid.txt"), Path.Combine(Application.streamingAssetsPath, "appid.txt") };
		foreach (string p in candidates)
		{
			try
			{
				if (File.Exists(p))
				{
					string id = File.ReadAllText(p).Trim();
					if (id.Length >= 32)
					{
						return id;
					}
				}
			}
			catch
			{
			}
		}
		return AppIdPlaceholder;
	}

	private void Connect()
	{
		if (PhotonNetwork.connected)
		{
			return;
		}
		string appId = LoadAppId();
		if (appId == AppIdPlaceholder)
		{
			status = "No Photon AppID. Put it in appid.txt (see README).";
			return;
		}
		if (PhotonNetwork.PhotonServerSettings == null)
		{
			PhotonNetwork.PhotonServerSettings = ScriptableObject.CreateInstance<ServerSettings>();
		}
		ServerSettings s = PhotonNetwork.PhotonServerSettings;
		s.HostType = ServerSettings.HostingOption.PhotonCloud;
		s.Protocol = ConnectionProtocol.Tcp;
		s.AppID = appId;
		s.JoinLobby = true;
		PhotonNetwork.autoJoinLobby = true;
		PhotonNetwork.playerName = playerName;
		status = "Connecting...";
		VitaNetLog.Write("coop: connecting as " + playerName);
		PhotonNetwork.ConnectUsingSettings(GameVersion);
	}

	private void OnJoinedLobby()
	{
		status = "Online. Host a game or join one.";
	}

	private void OnFailedToConnectToPhoton(DisconnectCause cause)
	{
		status = "Could not connect: " + cause;
	}

	private void OnConnectionFail(DisconnectCause cause)
	{
		status = "Connection lost: " + cause;
	}

	private void OnJoinedRoom()
	{
		status = PhotonNetwork.isMasterClient ? "Hosting. Press Start when everyone is in." : "Joined. Waiting for the host to start.";
		VitaNetLog.Write("coop: joined room " + PhotonNetwork.room.name + " players=" + PhotonNetwork.playerList.Length);
	}

	private void OnPhotonJoinRoomFailed(object[] codeAndMsg)
	{
		status = "Join failed: " + (codeAndMsg.Length > 1 ? codeAndMsg[1] : "");
	}

	private void OnPhotonPlayerDisconnected(PhotonPlayer other)
	{
		RemoteAvatar a;
		if (avatars.TryGetValue(other.ID, out a))
		{
			if (grannyTargetId == other.ID && granny != null)
			{
				SetGrannyTarget(0);
			}
			a.Destroy();
			avatars.Remove(other.ID);
		}
	}

	private void OnMasterClientSwitched(PhotonPlayer newMaster)
	{
		VitaNetLog.Write("coop: new host " + newMaster.name);
		if (PhotonNetwork.isMasterClient && granny != null)
		{
			SetGrannyPuppet(false);
			SetGrannyTarget(0);
		}
	}

	// ---------------------------------------------------------------- lobby

	private void Host()
	{
		RoomOptions o = new RoomOptions();
		o.maxPlayers = 4;
		o.isVisible = true;
		o.isOpen = true;
		PhotonNetwork.CreateRoom(playerName + "'s house", o, TypedLobby.Default);
		status = "Creating room...";
	}

	private void StartGame()
	{
		PhotonNetwork.room.open = false;
		PhotonNetwork.room.visible = false;
		int[] data = new int[]
		{
			UnityEngine.Random.Range(1, int.MaxValue),
			PlayerPrefs.GetInt("DiffData"),
			PlayerPrefs.GetInt("twoLocksOnOff"),
			PlayerPrefs.GetInt("fogOnOff"),
			PlayerPrefs.GetInt("fogOnExtreme")
		};
		RaiseEventOptions opt = new RaiseEventOptions();
		opt.Receivers = ReceiverGroup.All;
		PhotonNetwork.RaiseEvent(EvStart, data, true, opt);
	}

	private void OnStartReceived(int[] d)
	{
		pendingSeed = d[0];
		seedPending = true;
		PlayerPrefs.SetInt("DiffData", d[1]);
		PlayerPrefs.SetInt("twoLocksOnOff", d[2]);
		PlayerPrefs.SetInt("fogOnOff", d[3]);
		PlayerPrefs.SetInt("fogOnExtreme", d[4]);
		PlayerPrefs.SetInt("randomNR", 0);
		InCoopGame = true;
		panelOpen = false;
		SetMenuInput(true);
		VitaNetLog.Write("coop: start, seed=" + d[0] + " diff=" + d[1]);
		Resources.UnloadUnusedAssets();
		SceneManager.LoadScene(HouseScene);
	}

	private void OnSceneLoaded(Scene scene, LoadSceneMode mode)
	{
		foreach (RemoteAvatar a in avatars.Values)
		{
			a.Destroy();
		}
		avatars.Clear();
		localPlayer = null;
		granny = null;
		grannyEye = null;
		world.Reset();
		grannyTargetId = 0;
		releaseGrannyAt = -1f;
		GrannyTargetIsRemote = false;
		if (scene.name == HouseScene && seedPending)
		{
			// Same seed before any Start() runs -> same item layout on every client.
			UnityEngine.Random.InitState(pendingSeed);
			seedPending = false;
		}
		if (scene.name == MenuScene && InCoopGame)
		{
			InCoopGame = false;
			if (PhotonNetwork.inRoom)
			{
				PhotonNetwork.LeaveRoom();
			}
		}
	}

	private void SetMenuInput(bool enabled)
	{
		EventSystem es = EventSystem.current;
		if (es != null)
		{
			es.enabled = enabled;
		}
	}

	// ---------------------------------------------------------------- per frame

	private void Update()
	{
		string sceneName = SceneManager.GetActiveScene().name;
		if (sceneName == MenuScene && !InCoopGame)
		{
			if (!panelOpen && (Input.GetKeyDown(KeyCode.JoystickButton3) || Input.GetKeyDown(KeyCode.C)))
			{
				OpenPanel();
			}
			else if (panelOpen && !keyboardOpen)
			{
				HandlePanelInput();
			}
		}
		if (InCoopGame && sceneName == HouseScene && PhotonNetwork.inRoom)
		{
			HouseUpdate();
		}
		if (autoTest != null && sceneName == MenuScene && !InCoopGame)
		{
			AutoTestStep();
		}
	}

	// PC test aid (-cooptesthost / -cooptestjoin): connect, host or join, start with 2 players.
	private void AutoTestStep()
	{
		if (Time.unscaledTime < nextAutoStep)
		{
			return;
		}
		nextAutoStep = Time.unscaledTime + 1f;
		if (!PhotonNetwork.connected)
		{
			if (PhotonNetwork.connectionStateDetailed == PeerState.PeerCreated || PhotonNetwork.connectionStateDetailed == PeerState.Disconnected)
			{
				Connect();
			}
			return;
		}
		if (!PhotonNetwork.insideLobby && !PhotonNetwork.inRoom)
		{
			return;
		}
		if (autoTest == "host")
		{
			if (!PhotonNetwork.inRoom)
			{
				Host();
			}
			else if (PhotonNetwork.playerList.Length >= 2 && PhotonNetwork.room.open)
			{
				StartGame();
			}
		}
		else if (!PhotonNetwork.inRoom)
		{
			RoomInfo[] rooms = PhotonNetwork.GetRoomList();
			if (rooms.Length > 0)
			{
				PhotonNetwork.JoinRoom(rooms[0].name);
				nextAutoStep = Time.unscaledTime + 5f;
			}
		}
	}

	private void OpenPanel()
	{
		panelOpen = true;
		focus = 0;
		SetMenuInput(false);
		Connect();
	}

	private void ClosePanel()
	{
		panelOpen = false;
		SetMenuInput(true);
	}

	private void HandlePanelInput()
	{
		navCooldown -= Time.unscaledDeltaTime;
		float v = Input.GetAxisRaw("Vertical");
		if (Input.GetKeyDown(KeyCode.UpArrow))
		{
			v = 1f;
			navCooldown = 0f;
		}
		if (Input.GetKeyDown(KeyCode.DownArrow))
		{
			v = -1f;
			navCooldown = 0f;
		}
		if (Mathf.Abs(v) > 0.5f && navCooldown <= 0f && buttons.Count > 0)
		{
			focus = (focus + (v > 0f ? -1 : 1) + buttons.Count) % buttons.Count;
			navCooldown = 0.25f;
		}
		if (Mathf.Abs(v) < 0.2f && !Input.GetKey(KeyCode.UpArrow) && !Input.GetKey(KeyCode.DownArrow))
		{
			navCooldown = 0f;
		}
		if ((Input.GetKeyDown(KeyCode.JoystickButton0) || Input.GetKeyDown(KeyCode.Return)) && focus < buttons.Count)
		{
			buttons[focus].Value();
		}
		else if (Input.GetKeyDown(KeyCode.JoystickButton1) || Input.GetKeyDown(KeyCode.Escape))
		{
			Back();
		}
	}

	private void Back()
	{
		if (PhotonNetwork.inRoom)
		{
			PhotonNetwork.LeaveRoom();
			status = "Left the room.";
		}
		else
		{
			ClosePanel();
		}
	}

	private void EditName()
	{
		if (Application.platform == RuntimePlatform.PSP2)
		{
			keyboardOpen = VitaNativeKeyboard.Open(playerName, delegate(string text, bool done)
			{
				keyboardOpen = false;
				if (done && !string.IsNullOrEmpty(text))
				{
					SetName(text);
				}
			});
		}
		else
		{
			SetName("PC" + UnityEngine.Random.Range(100, 1000));
		}
	}

	private void SetName(string n)
	{
		n = n.Trim();
		if (n.Length > 16)
		{
			n = n.Substring(0, 16);
		}
		playerName = n;
		PlayerPrefs.SetString("coopName", n);
		PhotonNetwork.playerName = n;
	}

	// ---------------------------------------------------------------- house sync

	private void FindHouseObjects()
	{
		GameObject p = GameObject.Find("Player");
		if (p == null)
		{
			return;
		}
		localPlayer = p.transform;
		localController = p.GetComponent<FPSControllerNEW>();
		GameObject cam = GameObject.Find("Main Camera");
		localCamera = cam != null ? cam.transform : localPlayer;
		granny = UnityEngine.Object.FindObjectOfType<EnemyAIGranny>();
		if (granny != null)
		{
			grannyAgent = granny.GetComponent<NavMeshAgent>();
			grannyAnim = granny.animationHolder != null ? granny.animationHolder.GetComponent<Animation>() : null;
			grannyTargetPos = granny.transform.position;
			grannyTargetYaw = granny.transform.eulerAngles.y;
			foreach (EnemyEye e in UnityEngine.Object.FindObjectsOfType<EnemyEye>())
			{
				if (e.granny == granny.gameObject || grannyEye == null)
				{
					grannyEye = e;
				}
			}
			grannyEyeLocalTarget = grannyEye != null ? grannyEye.target : null;
			SetGrannyPuppet(!PhotonNetwork.isMasterClient);
		}
		CoopFaceCamera.View = localCamera;
		testCatchAt = testCatch ? Time.time + 25f : -1f;
		world.Debug = testAhead || Environment.CommandLine.Contains("-coopdebug");
		world.Begin(localPlayer, localCamera, granny != null ? granny.transform : null);
		world.TestAt = Environment.CommandLine.Contains("-cooptestworld") ? Time.time + 12f : -1f;
		VitaNetLog.Write("coop: house ready, granny=" + (granny != null) + " host=" + PhotonNetwork.isMasterClient);
	}

	private void SetGrannyPuppet(bool puppet)
	{
		grannyPuppet = puppet;
		granny.enabled = !puppet;
		if (grannyAgent != null)
		{
			grannyAgent.enabled = !puppet;
		}
	}

	private void HouseUpdate()
	{
		if (localPlayer == null)
		{
			FindHouseObjects();
			if (localPlayer == null)
			{
				return;
			}
		}
		if (Time.unscaledTime >= nextSend)
		{
			nextSend = Time.unscaledTime + 0.1f;
			SendPlayerState();
			if (PhotonNetwork.isMasterClient && granny != null)
			{
				SendGrannyState();
			}
		}
		world.Tick();
		world.RunTestIfDue(localCamera.position);
		if (!grannyPuppet && granny != null && PhotonNetwork.isMasterClient)
		{
			HostGrannyTargeting();
		}
		if (grannyPuppet && granny != null)
		{
			// The game re-enables Granny's AI at the start of each day; keep her a puppet.
			if (granny.enabled)
			{
				granny.enabled = false;
			}
			if (grannyAgent != null && grannyAgent.enabled)
			{
				grannyAgent.enabled = false;
			}
			Transform g = granny.transform;
			g.position = Vector3.Lerp(g.position, grannyTargetPos, Time.deltaTime * 10f);
			g.rotation = Quaternion.Slerp(g.rotation, Quaternion.Euler(0f, grannyTargetYaw, 0f), Time.deltaTime * 10f);
		}
		foreach (RemoteAvatar a in avatars.Values)
		{
			a.Tick(Time.deltaTime);
		}
		if (testAhead && Time.time >= nextDebug)
		{
			nextDebug = Time.time + 3f;
			string cams = "";
			Camera c = null;
			foreach (Camera cc in Camera.allCameras)
			{
				cams += cc.name + "(d" + cc.depth + ") ";
				if (c == null || cc.depth > c.depth)
				{
					c = cc;
				}
			}
			VitaNetLog.Write("coop: debug cameras " + cams + " localCam=" + localCamera.name + " fwd=" + localCamera.forward.ToString("F2"));
			foreach (KeyValuePair<int, RemoteAvatar> kv in avatars)
			{
				Vector3 v = c.WorldToViewportPoint(kv.Value.Root.position);
				VitaNetLog.Write("coop: debug cam=" + c.name + " fwd=" + c.transform.forward.ToString("F2") + " me=" + localPlayer.position.ToString("F1") + " avatar" + kv.Key + "=" + kv.Value.Root.position.ToString("F1") + " viewport=" + v.ToString("F2") + " visible=" + kv.Value.Visible);
			}
		}
	}

	// Host only: point Granny's AI at whichever player is nearest to her.
	private void HostGrannyTargeting()
	{
		if (releaseGrannyAt > 0f && Time.time >= releaseGrannyAt)
		{
			ReleaseGrannyAfterRemoteCatch();
		}
		if (testCatchAt > 0f && Time.time >= testCatchAt && grannyTargetId != 0 && !granny.playerGetCaught && grannyAgent != null && grannyAgent.enabled)
		{
			// PC test aid (-cooptestcatch): drop Granny beside the remote player she's chasing.
			RemoteAvatar ta;
			NavMeshHit hit;
			if (avatars.TryGetValue(grannyTargetId, out ta) && NavMesh.SamplePosition(ta.Root.position, out hit, 4f, NavMesh.AllAreas))
			{
				testCatchAt = -1f;
				grannyAgent.Warp(hit.position);
				granny.transform.LookAt(new Vector3(ta.Root.position.x, granny.transform.position.y, ta.Root.position.z));
				VitaNetLog.Write("coop: test - granny placed beside player " + grannyTargetId);
			}
		}
		if (Time.time < nextRetarget || granny.playerGetCaught)
		{
			return;
		}
		nextRetarget = Time.time + 0.25f;
		Vector3 g = granny.transform.position;
		int bestId = 0;
		float bestDist = Vector3.Distance(localCamera.position, g);
		float currentDist = grannyTargetId == 0 ? bestDist : float.MaxValue;
		foreach (KeyValuePair<int, RemoteAvatar> kv in avatars)
		{
			if (!kv.Value.Targetable)
			{
				continue;
			}
			float d = Vector3.Distance(kv.Value.Head.position, g);
			if (kv.Key == grannyTargetId)
			{
				currentDist = d;
			}
			if (d < bestDist)
			{
				bestDist = d;
				bestId = kv.Key;
			}
		}
		// Small margin so she doesn't flip between two players standing together.
		if (bestId != grannyTargetId && (currentDist == float.MaxValue || bestDist + 1.5f < currentDist))
		{
			SetGrannyTarget(bestId);
		}
	}

	private void SetGrannyTarget(int id)
	{
		if (granny == null || localPlayer == null)
		{
			return;
		}
		RemoteAvatar a = null;
		if (id != 0 && !avatars.TryGetValue(id, out a))
		{
			id = 0;
		}
		Transform body = id == 0 ? localPlayer : a.Root;
		Transform head = id == 0 ? localCamera : a.Head;
		Transform old = granny.player;
		granny.player = body;
		granny.playerPos = head;
		if (granny.target == old && old != null)
		{
			granny.target = body;
		}
		if (grannyEye != null)
		{
			grannyEye.target = id == 0 ? grannyEyeLocalTarget : body;
		}
		if (id != grannyTargetId)
		{
			granny.seePlayer = false;
			VitaNetLog.Write("coop: granny now targets " + (id == 0 ? "host" : ("player " + id)));
		}
		grannyTargetId = id;
		GrannyTargetIsRemote = id != 0;
	}

	// Called by EnemyAIGranny (host) when she reaches another console's player.
	public static void GrannyCaughtRemote(EnemyAIGranny ai)
	{
		if (Instance == null || Instance.grannyTargetId == 0)
		{
			return;
		}
		Instance.SendCaught(ai);
	}

	private void SendCaught(EnemyAIGranny ai)
	{
		int victim = grannyTargetId;
		VitaNetLog.Write("coop: granny caught player " + victim);
		RaiseEventOptions opt = new RaiseEventOptions();
		opt.TargetActors = new int[] { victim };
		PhotonNetwork.RaiseEvent(EvCaught, null, true, opt);
		if (grannyAnim != null && grannyAnim["Hit"] != null)
		{
			grannyAnim.CrossFade("Hit");
		}
		if (grannyAgent != null && grannyAgent.enabled)
		{
			grannyAgent.speed = 0f;
		}
		RemoteAvatar a;
		if (avatars.TryGetValue(victim, out a))
		{
			// They wake up in bed again; leave them alone until then.
			a.IgnoreUntil = Time.time + 15f;
		}
		releaseGrannyAt = Time.time + 4f;
	}

	private void ReleaseGrannyAfterRemoteCatch()
	{
		releaseGrannyAt = -1f;
		SetGrannyTarget(0);
		granny.playerGetCaught = false;
		granny.attackingPlayer = false;
		granny.huntPlayer = false;
		granny.seePlayer = false;
		granny.grannyIsFollow = false;
		granny.GrannyGonnaSmack = false;
		granny.playerNearGranny = false;
		// Same as a new day in single player: she walks back from her start spot.
		endDay ed = UnityEngine.Object.FindObjectOfType<endDay>();
		if (ed != null && ed.GrannyStartPos != null && grannyAgent != null && grannyAgent.enabled)
		{
			grannyAgent.Warp(ed.GrannyStartPos.position);
		}
		if (grannyAgent != null && grannyAgent.enabled)
		{
			grannyAgent.speed = granny.grannysVarSpeed;
		}
		granny.newNav();
		VitaNetLog.Write("coop: granny released");
	}

	// This console's player was caught by the host's Granny: play the normal caught scene.
	private void OnCaughtReceived()
	{
		if (granny == null || localPlayer == null)
		{
			return;
		}
		VitaNetLog.Write("coop: caught by granny");
		if (granny.player == null)
		{
			granny.player = localPlayer;
			granny.playerPos = localCamera;
			granny.Player = localPlayer.gameObject;
		}
		granny.playerGetCaught = true;
		granny.attackingPlayer = true;
		granny.StartCoroutine(granny.Playercaught());
	}

	private void SendPlayerState()
	{
		// Eye position: the Player root isn't at body height (it sits well below the camera).
		Vector3 pos = localCamera.position;
		if (testAhead)
		{
			Vector3 f = localCamera.forward;
			f.y = 0f;
			pos += f.normalized * 2.5f;
		}
		float pitch = localCamera.localEulerAngles.x;
		float crouch = (localController != null && localController.playerCrouch) ? 1f : 0f;
		float[] data = new float[] { pos.x, pos.y, pos.z, localPlayer.eulerAngles.y, pitch, crouch };
		PhotonNetwork.RaiseEvent(EvPlayer, data, false, null);
	}

	private void SendGrannyState()
	{
		string anim = "";
		float animSpeed = 1f;
		if (grannyAnim != null)
		{
			float best = 0f;
			foreach (AnimationState st in grannyAnim)
			{
				if (st.enabled && st.weight > best)
				{
					best = st.weight;
					anim = st.name;
					animSpeed = st.speed;
				}
			}
		}
		Vector3 p = granny.transform.position;
		object[] data = new object[] { new float[] { p.x, p.y, p.z, granny.transform.eulerAngles.y, animSpeed }, anim };
		PhotonNetwork.RaiseEvent(EvGranny, data, false, null);
	}

	private void OnEvent(byte code, object content, int senderId)
	{
		try
		{
			if (code == EvStart)
			{
				OnStartReceived((int[])content);
			}
			else if (code >= CoopWorld.EvAnim && code <= CoopWorld.EvExit && InCoopGame)
			{
				world.OnEvent(code, content);
			}
			else if (code == EvCaught && InCoopGame)
			{
				OnCaughtReceived();
			}
			else if (code == EvPlayer && InCoopGame && localPlayer != null)
			{
				float[] d = (float[])content;
				RemoteAvatar a;
				if (!avatars.TryGetValue(senderId, out a))
				{
					PhotonPlayer pp = PhotonPlayer.Find(senderId);
					a = new RemoteAvatar(senderId, pp != null ? pp.name : ("Player " + senderId), headHeight);
					avatars[senderId] = a;
					VitaNetLog.Write("coop: avatar for " + senderId + " at " + d[0].ToString("F1") + "," + d[1].ToString("F1") + "," + d[2].ToString("F1"));
				}
				a.SetTarget(new Vector3(d[0], d[1] - headHeight, d[2]), d[3], d[5] > 0.5f);
			}
			else if (code == EvGranny && grannyPuppet && granny != null)
			{
				object[] o = (object[])content;
				float[] d = (float[])o[0];
				string anim = (string)o[1];
				if (anim != grannyAnimName)
				{
					VitaNetLog.Write("coop: granny anim " + anim + " at " + d[0].ToString("F1") + "," + d[2].ToString("F1"));
				}
				grannyTargetPos = new Vector3(d[0], d[1], d[2]);
				grannyTargetYaw = d[3];
				if (grannyAnim != null && !string.IsNullOrEmpty(anim) && grannyAnim[anim] != null)
				{
					if (anim != grannyAnimName)
					{
						grannyAnim.CrossFade(anim);
						grannyAnimName = anim;
					}
					grannyAnim[anim].speed = d[4];
				}
			}
		}
		catch (Exception ex)
		{
			VitaNetLog.Write("coop: event " + code + " failed: " + ex.GetType().Name + " " + ex.Message);
		}
	}

	// ---------------------------------------------------------------- GUI

	private void OnGUI()
	{
		if (SceneManager.GetActiveScene().name != MenuScene || InCoopGame)
		{
			return;
		}
		float scale = Screen.height / 544f;
		GUI.matrix = Matrix4x4.Scale(new Vector3(scale, scale, 1f));
		float w = Screen.width / scale;
		EnsureStyles();
		if (!panelOpen)
		{
			if (GUI.Button(new Rect(16f, 470f, 200f, 56f), "CO-OP (△)", buttonStyle))
			{
				OpenPanel();
			}
			return;
		}
		GUI.Box(new Rect(0f, 0f, w, 544f), "");
		GUI.Box(new Rect(0f, 0f, w, 544f), "");
		GUI.Label(new Rect(30f, 16f, w - 60f, 40f), "GRANNY CO-OP   -   " + playerName, labelStyle);
		GUI.Label(new Rect(30f, 52f, w - 60f, 30f), status + "  [" + PhotonNetwork.connectionStateDetailed + "]", labelStyle);
		buttons.Clear();
		if (!PhotonNetwork.connected)
		{
			buttons.Add(new KeyValuePair<string, Action>("Connect", Connect));
		}
		else if (PhotonNetwork.inRoom)
		{
			string list = "Players: ";
			foreach (PhotonPlayer pl in PhotonNetwork.playerList)
			{
				list += pl.name + (pl.isMasterClient ? " (host)  " : "  ");
			}
			GUI.Label(new Rect(30f, 90f, w - 60f, 30f), list, labelStyle);
			if (PhotonNetwork.isMasterClient)
			{
				buttons.Add(new KeyValuePair<string, Action>("Start game", StartGame));
			}
			buttons.Add(new KeyValuePair<string, Action>("Leave room", Back));
		}
		else if (PhotonNetwork.insideLobby)
		{
			buttons.Add(new KeyValuePair<string, Action>("Host a game", Host));
			RoomInfo[] rooms = PhotonNetwork.GetRoomList();
			for (int i = 0; i < rooms.Length && i < 5; i++)
			{
				RoomInfo r = rooms[i];
				string rn = r.name;
				buttons.Add(new KeyValuePair<string, Action>("Join " + rn + "  (" + r.playerCount + "/" + r.maxPlayers + ")", delegate
				{
					PhotonNetwork.JoinRoom(rn);
					status = "Joining...";
				}));
			}
			buttons.Add(new KeyValuePair<string, Action>("Change name", EditName));
		}
		buttons.Add(new KeyValuePair<string, Action>("Back", ClosePanel));
		if (focus >= buttons.Count)
		{
			focus = buttons.Count - 1;
		}
		float y = 130f;
		for (int i = 0; i < buttons.Count; i++)
		{
			if (GUI.Button(new Rect(30f, y, 520f, 46f), buttons[i].Key, i == focus ? focusStyle : buttonStyle))
			{
				focus = i;
				buttons[i].Value();
			}
			y += 52f;
		}
		GUI.Label(new Rect(30f, 500f, w - 60f, 30f), "Up/Down select   X confirm   O back", labelStyle);
	}

	private void EnsureStyles()
	{
		if (buttonStyle != null)
		{
			return;
		}
		buttonStyle = new GUIStyle(GUI.skin.button);
		buttonStyle.fontSize = 22;
		buttonStyle.alignment = TextAnchor.MiddleLeft;
		buttonStyle.padding = new RectOffset(16, 8, 4, 4);
		focusStyle = new GUIStyle(buttonStyle);
		Texture2D t = new Texture2D(1, 1);
		t.SetPixel(0, 0, new Color(0.55f, 0.08f, 0.08f, 0.95f));
		t.Apply();
		focusStyle.normal.background = t;
		focusStyle.hover.background = t;
		focusStyle.normal.textColor = Color.white;
		labelStyle = new GUIStyle(GUI.skin.label);
		labelStyle.fontSize = 22;
		labelStyle.normal.textColor = Color.white;
	}

	// ---------------------------------------------------------------- avatar

	private class RemoteAvatar
	{
		private readonly GameObject root;

		private readonly Transform body;

		private Vector3 targetPos;

		private float targetYaw;

		private bool crouch;

		private bool placed;

		private readonly CapsuleCollider hitbox;

		private float lastUpdate;

		public readonly Transform Root;

		public readonly Transform Head;

		public float IgnoreUntil;

		public bool Visible
		{
			get { return body.GetComponent<Renderer>().isVisible; }
		}

		// Granny (host) may chase this player: recently heard from and not just caught.
		public bool Targetable
		{
			get { return placed && Time.time - lastUpdate < 2f && Time.time >= IgnoreUntil; }
		}

		public RemoteAvatar(int actorId, string name, float headHeight)
		{
			root = new GameObject("CoopPlayer" + actorId);
			Root = root.transform;
			Font font = Resources.GetBuiltinResource<Font>("Arial.ttf");
			// Unlit flat colour (the font's GUI/Text shader is always in the build), so other
			// players stay visible in the dark house.
			Texture2D white = new Texture2D(2, 2);
			white.SetPixels(new Color[] { Color.white, Color.white, Color.white, Color.white });
			white.Apply();
			Material bodyMat = new Material(font.material.shader);
			bodyMat.mainTexture = white;
			bodyMat.color = new Color(0.55f, 0.7f, 0.95f, 1f);
			bodyMat.renderQueue = 2450;
			Material eyeMat = new Material(bodyMat);
			eyeMat.color = new Color(0.05f, 0.05f, 0.1f, 1f);
			eyeMat.renderQueue = 2451;

			GameObject b = GameObject.CreatePrimitive(PrimitiveType.Capsule);
			UnityEngine.Object.Destroy(b.GetComponent<Collider>());
			b.transform.SetParent(root.transform, false);
			b.transform.localScale = new Vector3(0.5f, 0.8f, 0.5f);
			b.GetComponent<Renderer>().sharedMaterial = bodyMat;
			body = b.transform;
			GameObject eyes = GameObject.CreatePrimitive(PrimitiveType.Cube);
			UnityEngine.Object.Destroy(eyes.GetComponent<Collider>());
			eyes.transform.SetParent(body, false);
			eyes.transform.localPosition = new Vector3(0f, 0.6f, 0.45f);
			eyes.transform.localScale = new Vector3(0.6f, 0.12f, 0.15f);
			eyes.GetComponent<Renderer>().sharedMaterial = eyeMat;

			// Trigger collider: Granny's eye linecasts need something to hit, players walk through it.
			hitbox = root.AddComponent<CapsuleCollider>();
			hitbox.isTrigger = true;
			hitbox.radius = 0.3f;
			hitbox.height = 1.6f;

			GameObject h = new GameObject("Head");
			h.transform.SetParent(root.transform, false);
			h.transform.localPosition = new Vector3(0f, headHeight, 0f);
			Head = h.transform;

			GameObject label = new GameObject("Name");
			label.transform.SetParent(root.transform, false);
			label.transform.localPosition = new Vector3(0f, 1.05f, 0f);
			TextMesh tm = label.AddComponent<TextMesh>();
			tm.text = name;
			tm.characterSize = 0.05f;
			tm.fontSize = 48;
			tm.anchor = TextAnchor.MiddleCenter;
			tm.color = new Color(1f, 1f, 1f, 0.9f);
			tm.font = font;
			label.GetComponent<MeshRenderer>().material = font.material;
			label.AddComponent<CoopFaceCamera>();
		}

		public void SetTarget(Vector3 pos, float yaw, bool isCrouching)
		{
			targetPos = pos;
			targetYaw = yaw;
			crouch = isCrouching;
			lastUpdate = Time.time;
			if (!placed)
			{
				placed = true;
				root.transform.position = pos;
			}
		}

		public void Tick(float dt)
		{
			// Only the host's Granny looks for it; elsewhere it must not block raycasts.
			hitbox.enabled = PhotonNetwork.isMasterClient;
			root.transform.position = Vector3.Lerp(root.transform.position, targetPos, dt * 10f);
			root.transform.rotation = Quaternion.Slerp(root.transform.rotation, Quaternion.Euler(0f, targetYaw, 0f), dt * 10f);
			// Crouching already lowers the eye position we receive.
		}

		public void Destroy()
		{
			if (root != null)
			{
				UnityEngine.Object.Destroy(root);
			}
		}
	}
}
