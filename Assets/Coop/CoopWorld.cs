using System;
using System.Collections.Generic;
using System.Reflection;
using System.Text;
using ExitGames.Client.Photon;
using UnityEngine;

// Shares the house between co-op players:
//  - animated objects (doors, drawers, cupboards, car parts...): "object X started clip Y".
//    The game's door scripts react to which clip is playing, so tags, sounds and Granny's
//    navmesh follow by themselves. Doors Granny opens on the host are shared the same way.
//  - items: picking one up removes it everywhere, dropping one makes it appear everywhere.
//  - locks / things you use items on: tag, physics and visibility of those objects, plus the
//    exit-door progress (planks, padlocks, counter) kept in CheckExitDoor.
// Objects are matched between consoles by their path in the scene hierarchy, recorded
// at the same moment on every console (shortly after the house loads).
public class CoopWorld
{
	public const byte EvAnim = 10;
	public const byte EvItemGone = 11;
	public const byte EvItemSpawn = 12;
	public const byte EvItemPose = 13;
	public const byte EvLock = 14;
	public const byte EvExit = 15;

	private static readonly string[] ItemTags = new string[]
	{
		"avbitare", "hammer", "vas", "vas2", "safekey", "exitkey", "hanglockkey", "dpadlockCode", "armborst",
		"arrow", "weaponkey", "screwdriver", "plankawalk", "battery", "tb1", "tb2", "tb3", "tb4", "playhousekey",
		"melon", "teddy", "kugg1", "kugg2", "message", "brunnsvevpickup", "shotgun", "ammo", "shotgunp1",
		"shotgunp2", "shotgunp3", "carkey", "topplock", "carbattery", "gascan", "wrench", "sparkplug", "meat",
		"specialkey", "book"
	};

	private static readonly string[] UseTags = new string[]
	{
		"bluekabel", "bluekabelcellar", "bluekabelvind", "planka", "plankavind", "hanglock", "hanglockgarage",
		"phpadlock", "dpadlock", "batteryholder", "safedoor", "vapenskopdoor", "tavelbitar", "screw1", "screw2",
		"camera", "giljocutarea", "stortkugg", "brunn", "screwout1", "screwout2", "screwout3", "screwout4",
		"topplocksskruv", "topplockPlace", "carbatteryPlace", "fueltankPlace", "sparkplugPlace", "platevind",
		"vind2lock", "bookplace", "spak", "lockmotor", "sprint1", "sprint2", "prisondoorlocked", "bakluckaLocked"
	};

	// CheckExitDoor fields that are one-way progress flags.
	private static readonly string[] ExitFlags = new string[]
	{
		"lampa1ok", "lampa2ok", "planka1Bort", "planka2Bort", "hangLockBort", "DpadlockBort", "batteryLockOk",
		"extremeLockOk", "extraLockOK", "extraLockPlaced"
	};

	private class AnimEntry
	{
		public string Key;
		public Animation Anim;
		public AnimationState[] States;
		public bool[] WasPlaying;
		public float SendBudget;
	}

	private class LockEntry
	{
		public string Key;
		public GameObject Go;
		public Rigidbody Body;
		public string Tag;
		public bool Kinematic;
		public bool Active;
	}

	private class PendingPose
	{
		public string Key;
		public float At;
	}

	private readonly List<AnimEntry> anims = new List<AnimEntry>();
	private readonly Dictionary<string, AnimEntry> animByKey = new Dictionary<string, AnimEntry>();
	private readonly HashSet<Animation> knownAnims = new HashSet<Animation>();

	private readonly Dictionary<string, GameObject> items = new Dictionary<string, GameObject>();
	private readonly HashSet<GameObject> knownItems = new HashSet<GameObject>();
	private readonly List<PendingPose> pendingPoses = new List<PendingPose>();

	private readonly List<LockEntry> locks = new List<LockEntry>();
	private readonly Dictionary<string, LockEntry> lockByKey = new Dictionary<string, LockEntry>();

	private CheckExitDoor exitDoor;
	private readonly Dictionary<string, FieldInfo> exitFields = new Dictionary<string, FieldInfo>();
	private readonly Dictionary<string, bool> exitSnapshot = new Dictionary<string, bool>();
	private float exitCounter;

	private Dictionary<string, GameObject> prefabs;

	private Transform[] excludedRoots = new Transform[0];

	private bool active;
	private float startAt;
	private float nextScan;
	private float nextPoll;
	private int dropCounter;
	public bool Debug;

	public void Reset()
	{
		active = false;
		startAt = -1f;
		anims.Clear();
		animByKey.Clear();
		knownAnims.Clear();
		items.Clear();
		knownItems.Clear();
		pendingPoses.Clear();
		locks.Clear();
		lockByKey.Clear();
		exitDoor = null;
		exitSnapshot.Clear();
		prefabs = null;
	}

	// Called when the house is ready on this console. Registration waits a moment so every
	// console records the same state (items are placed during the first frames).
	public void Begin(params Transform[] excluded)
	{
		Reset();
		excludedRoots = excluded;
		startAt = Time.time + 3f;
	}

	public void Tick()
	{
		if (!active)
		{
			if (startAt > 0f && Time.time >= startAt)
			{
				Register();
				active = true;
			}
			return;
		}
		PollAnims();
		if (Time.time >= nextPoll)
		{
			nextPoll = Time.time + 0.25f;
			PollItems();
			PollLocks();
			PollExit();
			SendPendingPoses();
		}
		if (Time.time >= nextScan)
		{
			nextScan = Time.time + 1f;
			ScanNewAnims();
			ScanNewItems();
		}
	}

	// ------------------------------------------------------------------ registration

	private void Register()
	{
		ScanNewAnims();
		foreach (string tag in ItemTags)
		{
			foreach (GameObject c in FindTagged(tag))
			{
				GameObject item = ItemRoot(c);
				if (item != null && knownItems.Add(item))
				{
					items[KeyOf(item.transform)] = item;
				}
			}
		}
		foreach (string tag in UseTags)
		{
			foreach (GameObject go in FindTagged(tag))
			{
				AddLock(go);
			}
		}
		exitDoor = UnityEngine.Object.FindObjectOfType<CheckExitDoor>();
		if (exitDoor != null)
		{
			foreach (string f in ExitFlags)
			{
				FieldInfo fi = typeof(CheckExitDoor).GetField(f);
				if (fi != null && fi.FieldType == typeof(bool))
				{
					exitFields[f] = fi;
					exitSnapshot[f] = (bool)fi.GetValue(exitDoor);
				}
			}
			exitCounter = exitDoor.counter;
		}
		VitaNetLog.Write("coop: world registered anims=" + anims.Count + " items=" + items.Count + " locks=" + locks.Count + " exit=" + (exitDoor != null));
	}

	private static GameObject[] FindTagged(string tag)
	{
		try
		{
			return GameObject.FindGameObjectsWithTag(tag);
		}
		catch (UnityException)
		{
			return new GameObject[0];
		}
	}

	// PickUp destroys the collider's parent, so that is the item.
	private static GameObject ItemRoot(GameObject collider)
	{
		Transform p = collider.transform.parent;
		return p != null ? p.gameObject : collider;
	}

	private void AddLock(GameObject go)
	{
		string key = KeyOf(go.transform);
		if (lockByKey.ContainsKey(key))
		{
			return;
		}
		LockEntry e = new LockEntry();
		e.Key = key;
		e.Go = go;
		e.Body = go.GetComponent<Rigidbody>();
		e.Tag = go.tag;
		e.Kinematic = e.Body != null && e.Body.isKinematic;
		e.Active = go.activeSelf;
		locks.Add(e);
		lockByKey[key] = e;
	}

	private bool Excluded(Transform t)
	{
		for (Transform p = t; p != null; p = p.parent)
		{
			foreach (Transform r in excludedRoots)
			{
				if (r != null && p == r)
				{
					return true;
				}
			}
			if (p.GetComponent<Camera>() != null || p.GetComponent<Canvas>() != null || p.GetComponent<EnemyAIGranny>() != null)
			{
				return true;
			}
			string n = p.name;
			if (n.IndexOf("Player", StringComparison.OrdinalIgnoreCase) >= 0 || n.IndexOf("Spider", StringComparison.OrdinalIgnoreCase) >= 0 || n.StartsWith("CoopPlayer"))
			{
				return true;
			}
		}
		return false;
	}

	private void ScanNewAnims()
	{
		foreach (Animation a in UnityEngine.Object.FindObjectsOfType<Animation>())
		{
			if (knownAnims.Contains(a))
			{
				continue;
			}
			knownAnims.Add(a);
			if (Excluded(a.transform))
			{
				continue;
			}
			List<AnimationState> states = new List<AnimationState>();
			foreach (AnimationState s in a)
			{
				states.Add(s);
			}
			if (states.Count == 0)
			{
				continue;
			}
			AnimEntry e = new AnimEntry();
			e.Key = KeyOf(a.transform);
			e.Anim = a;
			e.States = states.ToArray();
			e.WasPlaying = new bool[e.States.Length];
			for (int i = 0; i < e.States.Length; i++)
			{
				e.WasPlaying[i] = e.States[i].enabled;
			}
			e.SendBudget = 4f;
			if (!animByKey.ContainsKey(e.Key))
			{
				anims.Add(e);
				animByKey[e.Key] = e;
			}
		}
	}

	private void ScanNewItems()
	{
		foreach (string tag in ItemTags)
		{
			foreach (GameObject c in FindTagged(tag))
			{
				GameObject item = ItemRoot(c);
				if (item == null || knownItems.Contains(item))
				{
					continue;
				}
				knownItems.Add(item);
				if (item.name.EndsWith("(Clone)"))
				{
					// Dropped by this player: tell the others to create the same item here.
					string key = "d" + PhotonNetwork.player.ID + "_" + (++dropCounter);
					items[key] = item;
					string prefab = item.name.Substring(0, item.name.Length - "(Clone)".Length);
					PhotonNetwork.RaiseEvent(EvItemSpawn, new object[] { key, prefab, Pose(item.transform) }, true, null);
					PendingPose pp = new PendingPose();
					pp.Key = key;
					pp.At = Time.time + 3f;
					pendingPoses.Add(pp);
					Log("drop " + key + " " + prefab);
				}
				else
				{
					// Appeared through the game's own logic, which runs on every console.
					items[KeyOf(item.transform)] = item;
				}
			}
		}
	}

	// Path of names from the scene root, with an index among same-named siblings.
	private static string KeyOf(Transform t)
	{
		StringBuilder sb = new StringBuilder();
		for (Transform p = t; p != null; p = p.parent)
		{
			int idx = 0;
			if (p.parent != null)
			{
				for (int i = 0; i < p.GetSiblingIndex(); i++)
				{
					if (p.parent.GetChild(i).name == p.name)
					{
						idx++;
					}
				}
			}
			sb.Insert(0, "/" + p.name + (idx > 0 ? "#" + idx : ""));
		}
		return sb.ToString();
	}

	private static float[] Pose(Transform t)
	{
		Vector3 p = t.position;
		Quaternion r = t.rotation;
		return new float[] { p.x, p.y, p.z, r.x, r.y, r.z, r.w };
	}

	private static void ApplyPose(GameObject go, float[] d)
	{
		go.transform.position = new Vector3(d[0], d[1], d[2]);
		go.transform.rotation = new Quaternion(d[3], d[4], d[5], d[6]);
		Rigidbody rb = go.GetComponent<Rigidbody>();
		if (rb != null && !rb.isKinematic)
		{
			rb.velocity = Vector3.zero;
			rb.angularVelocity = Vector3.zero;
		}
	}

	// ------------------------------------------------------------------ polling (send)

	private void PollAnims()
	{
		float dt = Time.deltaTime;
		for (int n = 0; n < anims.Count; n++)
		{
			AnimEntry e = anims[n];
			if (e.Anim == null)
			{
				continue;
			}
			e.SendBudget = Mathf.Min(4f, e.SendBudget + dt * 2f);
			AnimationState[] st = e.States;
			for (int i = 0; i < st.Length; i++)
			{
				bool playing = st[i] != null && st[i].enabled;
				if (playing && !e.WasPlaying[i] && e.SendBudget >= 1f)
				{
					e.SendBudget -= 1f;
					PhotonNetwork.RaiseEvent(EvAnim, new object[] { e.Key, st[i].name }, true, null);
					Log("anim " + e.Key + " " + st[i].name);
				}
				e.WasPlaying[i] = playing;
			}
		}
	}

	private void PollItems()
	{
		List<string> gone = null;
		foreach (KeyValuePair<string, GameObject> kv in items)
		{
			if (kv.Value == null)
			{
				if (gone == null)
				{
					gone = new List<string>();
				}
				gone.Add(kv.Key);
			}
		}
		if (gone == null)
		{
			return;
		}
		foreach (string k in gone)
		{
			items.Remove(k);
			PhotonNetwork.RaiseEvent(EvItemGone, k, true, null);
			Log("picked up " + k);
		}
	}

	private void PollLocks()
	{
		foreach (LockEntry e in locks)
		{
			if (e.Go == null)
			{
				continue;
			}
			bool kin = e.Body != null && e.Body.isKinematic;
			bool act = e.Go.activeSelf;
			string tag = e.Go.tag;
			if (tag != e.Tag || kin != e.Kinematic || act != e.Active)
			{
				e.Tag = tag;
				e.Kinematic = kin;
				e.Active = act;
				PhotonNetwork.RaiseEvent(EvLock, new object[] { e.Key, tag, kin, act }, true, null);
				Log("lock " + e.Key + " tag=" + tag + " kinematic=" + kin + " active=" + act);
			}
		}
	}

	private void PollExit()
	{
		if (exitDoor == null)
		{
			return;
		}
		List<string> changed = null;
		foreach (KeyValuePair<string, FieldInfo> kv in exitFields)
		{
			bool v = (bool)kv.Value.GetValue(exitDoor);
			if (v && !exitSnapshot[kv.Key])
			{
				if (changed == null)
				{
					changed = new List<string>();
				}
				changed.Add(kv.Key);
			}
			exitSnapshot[kv.Key] = v;
		}
		float delta = exitDoor.counter - exitCounter;
		exitCounter = exitDoor.counter;
		if (changed != null || delta > 0.001f)
		{
			string[] names = changed != null ? changed.ToArray() : new string[0];
			PhotonNetwork.RaiseEvent(EvExit, new object[] { names, Mathf.Max(0f, delta) }, true, null);
			Log("exit progress " + string.Join(",", names) + " counter+" + delta);
		}
	}

	private void SendPendingPoses()
	{
		for (int i = pendingPoses.Count - 1; i >= 0; i--)
		{
			PendingPose p = pendingPoses[i];
			if (Time.time < p.At)
			{
				continue;
			}
			pendingPoses.RemoveAt(i);
			GameObject go;
			if (items.TryGetValue(p.Key, out go) && go != null)
			{
				PhotonNetwork.RaiseEvent(EvItemPose, new object[] { p.Key, Pose(go.transform) }, true, null);
			}
		}
	}

	// ------------------------------------------------------------------ receiving

	public void OnEvent(byte code, object content)
	{
		if (!active)
		{
			return;
		}
		switch (code)
		{
			case EvAnim:
			{
				object[] o = (object[])content;
				AnimEntry e;
				if (animByKey.TryGetValue((string)o[0], out e) && e.Anim != null)
				{
					string clip = (string)o[1];
					if (e.Anim[clip] != null)
					{
						e.Anim.Play(clip);
						Log("recv anim " + e.Key + " " + clip);
						for (int i = 0; i < e.States.Length; i++)
						{
							e.WasPlaying[i] = e.States[i] != null && e.States[i].enabled;
						}
					}
				}
				break;
			}
			case EvItemGone:
			{
				string key = (string)content;
				GameObject go;
				if (items.TryGetValue(key, out go))
				{
					items.Remove(key);
					Log("recv gone " + key);
					if (go != null)
					{
						UnityEngine.Object.Destroy(go);
					}
				}
				break;
			}
			case EvItemSpawn:
			{
				object[] o = (object[])content;
				string key = (string)o[0];
				GameObject prefab = FindPrefab((string)o[1]);
				if (prefab == null || items.ContainsKey(key))
				{
					break;
				}
				float[] d = (float[])o[2];
				GameObject go = (GameObject)UnityEngine.Object.Instantiate(prefab, new Vector3(d[0], d[1], d[2]), new Quaternion(d[3], d[4], d[5], d[6]));
				items[key] = go;
				knownItems.Add(go);
				Log("recv spawn " + key);
				break;
			}
			case EvItemPose:
			{
				object[] o = (object[])content;
				GameObject go;
				if (items.TryGetValue((string)o[0], out go) && go != null)
				{
					ApplyPose(go, (float[])o[1]);
				}
				break;
			}
			case EvLock:
			{
				object[] o = (object[])content;
				LockEntry e;
				if (lockByKey.TryGetValue((string)o[0], out e) && e.Go != null)
				{
					e.Tag = (string)o[1];
					e.Kinematic = (bool)o[2];
					e.Active = (bool)o[3];
					e.Go.tag = e.Tag;
					if (e.Body != null)
					{
						e.Body.isKinematic = e.Kinematic;
					}
					e.Go.SetActive(e.Active);
				}
				break;
			}
			case EvExit:
			{
				object[] o = (object[])content;
				if (exitDoor == null)
				{
					break;
				}
				foreach (string f in (string[])o[0])
				{
					FieldInfo fi;
					if (exitFields.TryGetValue(f, out fi))
					{
						fi.SetValue(exitDoor, true);
						exitSnapshot[f] = true;
					}
				}
				float delta = (float)o[1];
				exitDoor.counter += delta;
				exitCounter = exitDoor.counter;
				break;
			}
		}
	}

	// Drop prefabs are the GameObject fields of the game's scripts (PickUp's newHammer etc.).
	private GameObject FindPrefab(string name)
	{
		if (prefabs == null)
		{
			prefabs = new Dictionary<string, GameObject>();
			foreach (MonoBehaviour mb in UnityEngine.Object.FindObjectsOfType<MonoBehaviour>())
			{
				if (mb == null || mb.GetType().Assembly != typeof(PickUp).Assembly)
				{
					continue;
				}
				foreach (FieldInfo fi in mb.GetType().GetFields(BindingFlags.Public | BindingFlags.Instance))
				{
					GameObject g = null;
					if (fi.FieldType == typeof(GameObject))
					{
						g = fi.GetValue(mb) as GameObject;
					}
					else if (fi.FieldType == typeof(Transform))
					{
						Transform tr = fi.GetValue(mb) as Transform;
						g = tr != null ? tr.gameObject : null;
					}
					// Prefab assets aren't part of the scene.
					if (g != null && !g.scene.IsValid() && !prefabs.ContainsKey(g.name))
					{
						prefabs[g.name] = g;
					}
				}
			}
		}
		GameObject p;
		prefabs.TryGetValue(name, out p);
		if (p == null)
		{
			VitaNetLog.Write("coop: no prefab for dropped item " + name);
		}
		return p;
	}

	// PC test aid (-cooptestworld): open the nearest closed door, pick up (destroy) the nearest
	// item and drop a hammer, as if this player had done it.
	public float TestAt = -1f;

	public void RunTestIfDue(Vector3 near)
	{
		if (!active || TestAt < 0f || Time.time < TestAt)
		{
			return;
		}
		TestAt = -1f;
		GameObject door = Nearest(FindTagged("innerdoorClosed"), near);
		if (door != null)
		{
			Animation da = door.GetComponent<Animation>();
			foreach (string clip in new string[] { "InnerdoorOpen_3", "InnerdoorOpen_2", "InnerdoorOpen_1", "InnerdoorOpen_0", "InnerdoorOpen" })
			{
				if (da[clip] != null)
				{
					da.Play(clip);
				}
			}
			VitaNetLog.Write("coop: test - opened door " + KeyOf(door.transform));
		}
		GameObject best = null;
		string bestKey = null;
		foreach (KeyValuePair<string, GameObject> kv in items)
		{
			if (kv.Value != null && (best == null || (kv.Value.transform.position - near).sqrMagnitude < (best.transform.position - near).sqrMagnitude))
			{
				best = kv.Value;
				bestKey = kv.Key;
			}
		}
		if (best != null)
		{
			UnityEngine.Object.Destroy(best);
			VitaNetLog.Write("coop: test - picked up " + bestKey);
		}
		PickUp pu = UnityEngine.Object.FindObjectOfType<PickUp>();
		if (pu != null && pu.newHammare != null)
		{
			UnityEngine.Object.Instantiate(pu.newHammare, near + Vector3.up, Quaternion.identity);
			VitaNetLog.Write("coop: test - dropped " + pu.newHammare.name);
		}
	}

	private static GameObject Nearest(GameObject[] list, Vector3 p)
	{
		GameObject best = null;
		foreach (GameObject g in list)
		{
			if (best == null || (g.transform.position - p).sqrMagnitude < (best.transform.position - p).sqrMagnitude)
			{
				best = g;
			}
		}
		return best;
	}

	private void Log(string s)
	{
		if (Debug)
		{
			VitaNetLog.Write("coop: world " + s);
		}
	}
}
