using System.Collections.Generic;
using System.IO;
using UnityEditor;
using UnityEngine;

public static class AutoBuilder
{
    private const string RawBuildPath = @"C:\Projects\Granny_Vita\Builds\PSP2_Raw";

    // PC build for testing co-op against a Vita (or a second PC window).
    public static void BuildWindows()
    {
        List<string> scenes = new List<string>();
        foreach (EditorBuildSettingsScene s in EditorBuildSettings.scenes)
        {
            if (s.enabled && !string.IsNullOrEmpty(s.path))
            {
                scenes.Add(s.path);
            }
        }
        PlayerSettings.SetApiCompatibilityLevel(BuildTargetGroup.Standalone, ApiCompatibilityLevel.NET_4_6);
        PlayerSettings.defaultIsFullScreen = false;
        PlayerSettings.defaultScreenWidth = 960;
        PlayerSettings.defaultScreenHeight = 544;
        PlayerSettings.displayResolutionDialog = ResolutionDialogSetting.Disabled;
        PlayerSettings.runInBackground = true;
        string result = BuildPipeline.BuildPlayer(scenes.ToArray(), @"C:\Projects\Granny_Vita\Builds\Win\Granny.exe", BuildTarget.StandaloneWindows64, BuildOptions.None);
        Debug.Log("[AutoBuilder] Windows build: " + (string.IsNullOrEmpty(result) ? "ok" : result));
    }

    public static void BuildVita()
    {
        AssetDatabase.Refresh(ImportAssetOptions.ForceUpdate);
        PlayerSettings.strippingLevel = StrippingLevel.Disabled;
        PlayerSettings.scriptingRuntimeVersion = ScriptingRuntimeVersion.Latest;
        PlayerSettings.SetApiCompatibilityLevel(BuildTargetGroup.Standalone, ApiCompatibilityLevel.NET_4_6);
        PlayerSettings.SetApiCompatibilityLevel(BuildTargetGroup.PSP2, ApiCompatibilityLevel.NET_4_6);

        // Own title ID (GRMP00001) so this installs beside the original Granny PSV port.
        PlayerSettings.productName = "Granny";
        PlayerSettings.PSVita.shortTitle = "Granny";
        PlayerSettings.PSVita.contentID = "GR0000-GRMP00001_00-GRANNYCOOPVITA00";

        List<string> scenes = new List<string>();
        foreach (EditorBuildSettingsScene s in EditorBuildSettings.scenes)
        {
            if (s.enabled && !string.IsNullOrEmpty(s.path))
            {
                scenes.Add(s.path);
            }
        }
        Debug.Log("[AutoBuilder] Building " + scenes.Count + " scene(s) for PSP2 into " + RawBuildPath);

        if (Directory.Exists(RawBuildPath))
        {
            Directory.Delete(RawBuildPath, true);
        }
        Directory.CreateDirectory(RawBuildPath);

        string result = BuildPipeline.BuildPlayer(scenes.ToArray(), RawBuildPath, BuildTarget.PSP2, System.Environment.GetEnvironmentVariable("GRANNY_DEV") == "1" ? BuildOptions.Development : BuildOptions.None);

        // Unity 2017 reports an "N errors" string even on success; the .self is the real signal.
        string[] players = Directory.GetFiles(RawBuildPath, "*.self", SearchOption.TopDirectoryOnly);
        if (players.Length > 0 && new FileInfo(players[0]).Length > 0)
        {
            if (!string.IsNullOrEmpty(result))
            {
                Debug.LogWarning("[AutoBuilder] BuildPlayer reported: " + result);
            }
            Debug.Log("[AutoBuilder] PSP2 build succeeded.");
        }
        else
        {
            Debug.LogError("[AutoBuilder] PSP2 build failed: " + result);
        }
    }
}
