using UnityEngine;

// Keeps a co-op player's name label turned toward the local player's view.
// (Camera.main is Granny's eye camera in the house scene, so it can't be used.)
public class CoopFaceCamera : MonoBehaviour
{
	public static Transform View;

	private void LateUpdate()
	{
		if (View != null)
		{
			transform.rotation = Quaternion.LookRotation(transform.position - View.position);
		}
	}
}
