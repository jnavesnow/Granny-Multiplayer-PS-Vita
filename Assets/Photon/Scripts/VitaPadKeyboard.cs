using System;
using UnityEngine;

// Small in-game keyboard driven by Vita controls.
//
// Vita3K maps laptop letters to Vita buttons, so host typing normally never
// reaches Unity's Input.inputString. This overlay lets the player enter a name
// with the D-pad/left stick and Cross, while still accepting real characters if
// a platform does provide them through Input.inputString.
public sealed class VitaPadKeyboard : MonoBehaviour
{
	private const int MaxLength = 14;
	private const int Columns = 10;

	private static readonly string[] Keys = BuildKeys();

	private static VitaPadKeyboard instance;

	private string text;
	private Action<string, bool> onDone;
	private int selected;
	private bool active;
	private float nextMove;

	public static bool Open(string currentText, Action<string, bool> onDone)
	{
		if (instance != null)
		{
			return false;
		}

		GameObject host = new GameObject("VitaPadKeyboard");
		instance = host.AddComponent<VitaPadKeyboard>();
		instance.Begin(currentText ?? string.Empty, onDone);
		return true;
	}

	public static void Cancel()
	{
		if (instance != null && instance.active)
		{
			instance.Finish(instance.text, false);
		}
	}

	private static string[] BuildKeys()
	{
		const string characters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-";
		string[] result = new string[characters.Length + 3];
		for (int i = 0; i < characters.Length; i++)
		{
			result[i] = characters.Substring(i, 1);
		}
		result[characters.Length] = "DEL";
		result[characters.Length + 1] = "OK";
		result[characters.Length + 2] = "CANCEL";
		return result;
	}

	private void Begin(string currentText, Action<string, bool> callback)
	{
		text = currentText;
		if (text.Length > MaxLength)
		{
			text = text.Substring(0, MaxLength);
		}
		onDone = callback;
		selected = 0;
		active = true;
		nextMove = 0f;
	}

	private void Update()
	{
		if (!active || instance != this)
		{
			return;
		}

		if (Input.GetAxisRaw("Horizontal") < -0.5f || Input.GetKeyDown(KeyCode.LeftArrow))
		{
			Move(-1);
		}
		else if (Input.GetAxisRaw("Horizontal") > 0.5f || Input.GetKeyDown(KeyCode.RightArrow))
		{
			Move(1);
		}
		if (Input.GetAxisRaw("Vertical") > 0.5f || Input.GetKeyDown(KeyCode.UpArrow))
		{
			Move(-Columns);
		}
		else if (Input.GetAxisRaw("Vertical") < -0.5f || Input.GetKeyDown(KeyCode.DownArrow))
		{
			Move(Columns);
		}

		if (Input.GetKeyDown(KeyCode.Return) || Input.GetKeyDown(KeyCode.Mouse0))
		{
			Activate(selected);
			return;
		}
		if (Input.GetKeyDown(KeyCode.JoystickButton1) || Input.GetKeyDown(KeyCode.Backspace))
		{
			Finish(text, false);
			return;
		}

		string typed = Input.inputString;
		for (int i = 0; i < typed.Length; i++)
		{
			char c = typed[i];
			if (c == '\b')
			{
				DeleteLast();
			}
			else if (c == '\r' || c == '\n')
			{
				Finish(text, true);
				return;
			}
			else if (IsAllowed(c))
			{
				Append(char.ToUpper(c));
			}
		}
	}

	private void OnGUI()
	{
		if (!active || instance != this)
		{
			return;
		}

		float width = Mathf.Min(Screen.width * 0.92f, 900f);
		float height = Mathf.Min(Screen.height * 0.58f, 460f);
		Rect area = new Rect((Screen.width - width) * 0.5f, (Screen.height - height) * 0.5f, width, height);
		GUI.Box(area, "Nickname Ã¢â‚¬â€ Pad Keyboard");

		GUI.Label(new Rect(area.x + 12f, area.y + 28f, area.width - 24f, 28f), text + "_");

		int rows = Mathf.CeilToInt((float)Keys.Length / Columns);
		float keyWidth = (area.width - 24f - (Columns - 1) * 4f) / Columns;
		float keyHeight = (area.height - 78f - (rows - 1) * 4f) / rows;

		for (int i = 0; i < Keys.Length; i++)
		{
			int column = i % Columns;
			int row = i / Columns;
			Rect rect = new Rect(
				area.x + 12f + column * (keyWidth + 4f),
				area.y + 62f + row * (keyHeight + 4f),
				keyWidth,
				keyHeight);
			string label = (i == selected) ? "> " + Keys[i] : Keys[i];
			if (GUI.Button(rect, label))
			{
				selected = i;
				Activate(i);
				return;
			}
		}
	}

	private void Move(int delta)
	{
		if (Time.unscaledTime < nextMove)
		{
			return;
		}
		selected = (selected + delta) % Keys.Length;
		if (selected < 0)
		{
			selected += Keys.Length;
		}
		nextMove = Time.unscaledTime + 0.12f;
	}

	private void Activate(int index)
	{
		if (index < 0 || index >= Keys.Length)
		{
			return;
		}
		if (index == Keys.Length - 1)
		{
			Finish(text, false);
		}
		else if (index == Keys.Length - 2)
		{
			Finish(text, true);
		}
		else if (index == Keys.Length - 3)
		{
			DeleteLast();
		}
		else
		{
			Append(Keys[index][0]);
		}
	}

	private void Append(char c)
	{
		if (text.Length < MaxLength)
		{
			text += c;
		}
	}

	private void DeleteLast()
	{
		if (text.Length > 0)
		{
			text = text.Substring(0, text.Length - 1);
		}
	}

	private static bool IsAllowed(char c)
	{
		return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
	}

	private void Finish(string finalText, bool done)
	{
		if (!active)
		{
			return;
		}
		active = false;
		instance = null;
		if (onDone != null)
		{
			onDone(finalText ?? string.Empty, done);
		}
		Destroy(gameObject);
	}
}
