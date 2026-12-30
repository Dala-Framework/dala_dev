defmodule Mix.Tasks.Dala.EnableFeaturesTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    prev_hooks = Application.get_env(:dala_dev, :enable_task_hooks)
    Application.delete_env(:dala_dev, :enable_task_hooks)
    cwd = File.cwd!()
    dir = Path.join(System.tmp_dir!(), "dala_enable_feat_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    on_exit(fn ->
      File.cd!(cwd)
      File.rm_rf!(dir)

      if prev_hooks,
        do: Application.put_env(:dala_dev, :enable_task_hooks, prev_hooks),
        else: Application.delete_env(:dala_dev, :enable_task_hooks)
    end)

    # minimal project structure
    File.write!(Path.join(dir, "mix.exs"), """
    defmodule MyApp.MixProject do
      def project, do: [app: :my_app]
    end
    """)

    File.mkdir_p!(Path.join(dir, "ios/MyApp"))

    File.write!(Path.join(dir, "ios/MyApp/Info.plist"), """
    <?xml version="1.0" encoding="UTF-8"?>
    <plist version="1.0">
    <dict>
      <key>CFBundleIdentifier</key>
      <string>com.example.myapp</string>
    </dict>
    </plist>
    """)

    File.mkdir_p!(Path.join(dir, "android/app/src/main"))

    File.write!(Path.join(dir, "android/app/src/main/AndroidManifest.xml"), """
    <manifest xmlns:android="http://schemas.android.com/apk/res/android">
        <application android:label="MyApp">
        </application>
    </manifest>
    """)

    File.mkdir_p!(Path.join(dir, "assets/js"))

    File.write!(Path.join(dir, "assets/js/app.js"), """
    import "phoenix_html"
    import {Socket} from "phoenix"

    const liveSocket = new LiveSocket("/live", Socket, {hooks: {}})
    """)

    File.mkdir_p!(Path.join(dir, "lib/my_app_web/components/layouts"))

    File.write!(Path.join(dir, "lib/my_app_web/components/layouts/root.html.heex"), """
    <html>
      <body>
        <%= @inner_content %>
      </body>
    </html>
    """)

    File.cd!(dir)
    %{dir: dir}
  end

  test "enables camera, photo_library, location and notifications" do
    output =
      capture_io(fn ->
        Mix.Tasks.Dala.Enable.run(["camera", "photo_library", "location", "notifications"])
      end)

    assert output =~ "Done."
    plist = File.read!(Path.join(File.cwd!(), "ios/MyApp/Info.plist"))
    assert plist =~ "NSCameraUsageDescription"
    assert plist =~ "NSPhotoLibraryAddUsageDescription"
    assert plist =~ "NSLocationWhenInUseUsageDescription"

    manifest = File.read!(Path.join(File.cwd!(), "android/app/src/main/AndroidManifest.xml"))
    assert manifest =~ "android.permission.CAMERA"
    assert manifest =~ "ACCESS_FINE_LOCATION"
  end

  test "enables file_sharing (plist bool keys + FileProvider)" do
    output = capture_io(fn -> Mix.Tasks.Dala.Enable.run(["file_sharing"]) end)
    assert output =~ "Done."

    plist = File.read!(Path.join(File.cwd!(), "ios/MyApp/Info.plist"))
    assert plist =~ "UIFileSharingEnabled"
    assert plist =~ "<true/>"
    assert plist =~ "LSSupportsOpeningDocumentsInPlace"

    manifest = File.read!(Path.join(File.cwd!(), "android/app/src/main/AndroidManifest.xml"))
    assert manifest =~ "FileProvider"

    assert File.exists?(
             Path.join(File.cwd!(), "android/app/src/main/res/xml/file_provider_paths.xml")
           )
  end

  test "enables liveview (screen, hook, bridge, dala.exs, network config)" do
    output = capture_io(fn -> Mix.Tasks.Dala.Enable.run(["liveview"]) end)
    assert output =~ "Done."

    cwd = File.cwd!()
    assert File.exists?(Path.join(cwd, "lib/my_app/dala_screen.ex"))
    app_js = File.read!(Path.join(cwd, "assets/js/app.js"))
    assert app_js =~ "DalaHook"
    html = File.read!(Path.join(cwd, "lib/my_app_web/components/layouts/root.html.heex"))
    assert html =~ "dala-bridge"
    assert File.read!(Path.join(cwd, "dala.exs")) =~ "liveview_port"
    manifest = File.read!(Path.join(cwd, "android/app/src/main/AndroidManifest.xml"))
    assert manifest =~ "networkSecurityConfig"

    assert File.exists?(
             Path.join(cwd, "android/app/src/main/res/xml/network_security_config.xml")
           )
  end
end
