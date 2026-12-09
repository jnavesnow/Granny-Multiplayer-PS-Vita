using System;
using System.Collections;
using UnityEngine;

// Opens the PS Vita native on-screen keyboard and reports the final text.
//
// A pad-driven fallback keyboard is opened at the same time. Vita3K maps host
// keyboard letters to Vita buttons, so native text events do not always reach
// Unity; the pad keyboard guarantees a name can still be entered. Whichever
// keyboard finishes first wins.
public sealed class VitaNativeKeyboard : MonoBehaviour
{
	public delegate void ClosedCallback(string text, bool done);

	private static VitaNativeKeyboard instance;

	private ClosedCallback callback;
	private TouchScreenKeyboard native;
	private bool finished;

	public static bool Open(string currentText, ClosedCallback onClosed)
	{
		if (instance != null)
		{
			return false;
		}

		GameObject host = new GameObject("VitaNativeKeyboard");
		instance = host.AddComponent<VitaNativeKeyboard>();
		instance.Begin(currentText ?? string.Empty, onClosed);
		return true;
	}

	private void Begin(string currentText, ClosedCallback onClosed)
	{
		callback = onClosed;
		native = TouchScreenKeyboard.Open(currentText, TouchScreenKeyboardType.Default);
		VitaPadKeyboard.Open(currentText, delegate(string text, bool done)
		{
			Complete(text, done);
		});
		StartCoroutine(WaitForNative(currentText));
	}

	private IEnumerator WaitForNative(string currentText)
	{
		yield return null;

		bool wasVisible = false;
		while (native != null && !native.done && !native.wasCanceled)
		{
			if (native.active)
			{
				wasVisible = true;
			}
			yield return null;
		}

		// If the native keyboard never appeared, the pad keyboard owns the input.
		if (!wasVisible)
		{
			yield break;
		}

		string result = (native == null) ? currentText : native.text;
		bool done = native != null && native.done;
		Complete(result, done);
	}

	private void Complete(string text, bool done)
	{
		if (finished)
		{
			return;
		}
		finished = true;

		if (native != null && native.active)
		{
			native.active = false;
		}
		VitaPadKeyboard.Cancel();

		instance = null;
		if (callback != null)
		{
			callback(text ?? string.Empty, done);
		}
		Destroy(gameObject);
	}
}
