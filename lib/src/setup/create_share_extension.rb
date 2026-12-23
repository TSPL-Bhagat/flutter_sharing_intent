# Creates the iOS Share Extension of a Flutter app, the part of the setup that only Xcode normally
# does. Run by `dart run flutter_sharing_intent:setup` (never by hand), with the Ruby `xcodeproj`
# gem that CocoaPods installs.
#
#   ruby create_share_extension.rb <ios dir> <extension name> [--dry-run]
#
# What it does (each step is skipped when it is already done, so it is safe to run twice):
#   1. adds an app-extension target (Swift, same deployment target / team as Runner)
#   2. writes <ios>/<name>/ShareViewController.swift, Info.plist and <name>.entitlements
#   3. adds the App Groups capability (group.<app bundle id>) to Runner and the extension
#   4. embeds the extension into Runner, ahead of "Thin Binary" (avoids Xcode's build cycle)
#   5. links the Flutter plugins into the extension (Swift Package Manager, or the Podfile)
#
# Exit codes: 0 done or nothing to do, 1 error (nothing was written), 3 cannot run (the gem is missing).

begin
  require 'xcodeproj'
rescue LoadError
  warn 'The Ruby gem "xcodeproj" is not installed (it comes with CocoaPods).'
  exit 3
end
require 'fileutils'

ios_dir = ARGV[0]
name = (ARGV[1] || 'ShareExtension').strip
dry_run = ARGV.include?('--dry-run')

def say(message)
  puts "  - #{message}"
end

def fail!(message)
  warn "  ! #{message}"
  exit 1
end

fail!('usage: create_share_extension.rb <ios dir> <extension name> [--dry-run]') if ios_dir.nil?
fail!("extension name must be letters and digits only (got #{name.inspect})") unless name =~ /\A[A-Za-z][A-Za-z0-9]*\z/

project_path = File.join(ios_dir, 'Runner.xcodeproj')
fail!("#{project_path} not found (is this the app's ios directory?)") unless File.directory?(project_path)

project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |t| t.name == 'Runner' }
fail!('no target named "Runner" in the project') if runner.nil?

# ---- Already set up? --------------------------------------------------------------------------
extension_type = 'com.apple.product-type.app-extension'
existing = project.targets.select { |t| t.product_type == extension_type }
unless existing.empty?
  say "the project already has an app extension (#{existing.map(&:name).join(', ')}): nothing to create"
  say 'to start over, remove that target in Xcode first'
  exit 0
end
extension_dir = File.join(ios_dir, name)
fail!("#{extension_dir} already exists but is not a target of the project; move or delete it first") if File.exist?(extension_dir)

# ---- Facts about the app ----------------------------------------------------------------------
def setting(target, key, config = 'Release')
  value = target.build_configurations.find { |c| c.name == config }&.build_settings&.[](key)
  value.is_a?(Array) ? value.join(' ') : value
end

bundle_id = setting(runner, 'PRODUCT_BUNDLE_IDENTIFIER')
if bundle_id.nil? || bundle_id.include?('$(')
  fail!("cannot read Runner's bundle identifier (got #{bundle_id.inspect}); set a plain value in Xcode first")
end
deployment = (setting(runner, 'IPHONEOS_DEPLOYMENT_TARGET') || project.build_configurations.first.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] || '13.0').to_s
deployment = '13.0' if deployment.to_f < 13.0
team = setting(runner, 'DEVELOPMENT_TEAM')
group_id = "group.#{bundle_id}"
extension_bundle_id = "#{bundle_id}.#{name}"
say "app bundle id #{bundle_id}, deployment target #{deployment}, team #{team || '(none yet)'}"
say "App Group #{group_id}, extension bundle id #{extension_bundle_id}"

# ---- Files ------------------------------------------------------------------------------------
view_controller = <<~SWIFT
  // Created by `dart run flutter_sharing_intent:setup`.
  //
  // If you get a `no such module 'flutter_sharing_intent'` error, go to Build Phases of your
  // Runner target and move `Embed Foundation Extensions` above `Thin Binary`.

  import flutter_sharing_intent

  class ShareViewController: FSIShareViewController {

      // Override this method to return false if you don't want to redirect
      // to the host app automatically. Default is true.
      // override func shouldAutoRedirect() -> Bool {
      //     return false
      // }

  }
SWIFT

info_plist = <<~PLIST
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0">
  <dict>
  	<key>CFBundleDevelopmentRegion</key>
  	<string>$(DEVELOPMENT_LANGUAGE)</string>
  	<key>CFBundleDisplayName</key>
  	<string>$(PRODUCT_NAME)</string>
  	<key>CFBundleExecutable</key>
  	<string>$(EXECUTABLE_NAME)</string>
  	<key>CFBundleIdentifier</key>
  	<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  	<key>CFBundleInfoDictionaryVersion</key>
  	<string>6.0</string>
  	<key>CFBundleName</key>
  	<string>$(PRODUCT_NAME)</string>
  	<key>CFBundlePackageType</key>
  	<string>$(PRODUCT_BUNDLE_PACKAGE_TYPE)</string>
  	<key>CFBundleShortVersionString</key>
  	<string>$(FLUTTER_BUILD_NAME)</string>
  	<key>CFBundleVersion</key>
  	<string>$(FLUTTER_BUILD_NUMBER)</string>
  	<key>NSExtension</key>
  	<dict>
  		<key>NSExtensionAttributes</key>
  		<dict>
  			<key>PHSupportedMediaTypes</key>
  			<array>
  				<string>Video</string>
  				<string>Image</string>
  			</array>
  			<key>NSExtensionActivationRule</key>
  			<dict>
  				<key>NSExtensionActivationDictionaryVersion</key>
  				<integer>2</integer>
  				<key>NSExtensionActivationSupportsText</key>
  				<true/>
  				<key>NSExtensionActivationSupportsWebURLWithMaxCount</key>
  				<integer>1</integer>
  				<key>NSExtensionActivationSupportsImageWithMaxCount</key>
  				<integer>20</integer>
  				<key>NSExtensionActivationSupportsMovieWithMaxCount</key>
  				<integer>10</integer>
  				<key>NSExtensionActivationSupportsFileWithMaxCount</key>
  				<integer>10</integer>
  				<key>NSExtensionActivationSupportsPlainText</key>
  				<true/>
  			</dict>
  		</dict>
  		<key>NSExtensionPrincipalClass</key>
  		<string>$(PRODUCT_MODULE_NAME).ShareViewController</string>
  		<key>NSExtensionPointIdentifier</key>
  		<string>com.apple.share-services</string>
  	</dict>
  </dict>
  </plist>
PLIST

# ---- Plan (dry run stops here) ----------------------------------------------------------------
if dry_run
  say "would create #{extension_dir}/ShareViewController.swift, Info.plist, #{name}.entitlements"
  say "would add target #{name}, embed it in Runner before \"Thin Binary\", add the App Groups capability to both targets"
  say 'dry run: no file was written'
  exit 0
end

# ---- Back up the project ----------------------------------------------------------------------
pbxproj = File.join(project_path, 'project.pbxproj')
FileUtils.cp(pbxproj, "#{pbxproj}.bak") unless File.exist?("#{pbxproj}.bak")
say "saved a backup: #{pbxproj}.bak"

# ---- 1. Target --------------------------------------------------------------------------------
extension = project.new_target(:app_extension, name, :ios, deployment)
runner_configs = runner.build_configurations.each_with_object({}) { |c, h| h[c.name] = c }
extension.build_configurations.each do |config|
  settings = config.build_settings
  settings['PRODUCT_BUNDLE_IDENTIFIER'] = extension_bundle_id
  settings['PRODUCT_NAME'] = '$(TARGET_NAME)'
  settings['INFOPLIST_FILE'] = "#{name}/Info.plist"
  settings['GENERATE_INFOPLIST_FILE'] = 'NO'
  settings['CODE_SIGN_ENTITLEMENTS'] = "#{name}/#{name}.entitlements"
  settings['CODE_SIGN_STYLE'] = 'Automatic'
  settings['DEVELOPMENT_TEAM'] = team if team
  settings['SWIFT_VERSION'] = '5.0'
  settings['TARGETED_DEVICE_FAMILY'] = '1,2'
  settings['IPHONEOS_DEPLOYMENT_TARGET'] = deployment
  settings['SKIP_INSTALL'] = 'YES'
  settings['CURRENT_PROJECT_VERSION'] = '1'
  settings['MARKETING_VERSION'] = '1.0'
  settings['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  # Same Flutter .xcconfig as Runner, so FLUTTER_BUILD_NAME / FLUTTER_BUILD_NUMBER have a value.
  runner_config = runner_configs[config.name]
  config.base_configuration_reference = runner_config.base_configuration_reference if runner_config
end
say "added target #{name}"

# ---- 2. Files ---------------------------------------------------------------------------------
FileUtils.mkdir_p(extension_dir)
File.write(File.join(extension_dir, 'ShareViewController.swift'), view_controller)
File.write(File.join(extension_dir, 'Info.plist'), info_plist)
group = project.main_group.new_group(name, name)
source_ref = group.new_file('ShareViewController.swift')
group.new_file('Info.plist')
group.new_file("#{name}.entitlements")
extension.source_build_phase.add_file_reference(source_ref)
say "wrote #{name}/ShareViewController.swift, Info.plist and #{name}.entitlements"

def write_entitlements(path, groups)
  data = File.exist?(path) ? Xcodeproj::Plist.read_from_path(path) : {}
  data['com.apple.security.application-groups'] = ((data['com.apple.security.application-groups'] || []) + groups).uniq
  Xcodeproj::Plist.write_to_path(data, path)
end

# ---- 3. App Groups ----------------------------------------------------------------------------
write_entitlements(File.join(extension_dir, "#{name}.entitlements"), [group_id])
runner_entitlements = setting(runner, 'CODE_SIGN_ENTITLEMENTS')
if runner_entitlements.nil?
  runner_entitlements = 'Runner/Runner.entitlements'
  runner_group = project.main_group.children.find { |c| c.display_name == 'Runner' }
  (runner_group || project.main_group).new_file('Runner.entitlements') unless project.files.any? { |f| f.path == 'Runner.entitlements' }
  runner.build_configurations.each { |c| c.build_settings['CODE_SIGN_ENTITLEMENTS'] = runner_entitlements }
end
write_entitlements(File.join(ios_dir, runner_entitlements), [group_id])
say "App Groups capability (#{group_id}) on Runner (#{runner_entitlements}) and #{name}"

# ---- 4. Embed ---------------------------------------------------------------------------------
embed = runner.build_phases.find do |p|
  p.is_a?(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase) && p.name.to_s =~ /Embed (Foundation|App) Extensions/
end
if embed.nil?
  embed = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
  embed.name = 'Embed Foundation Extensions'
  embed.symbol_dst_subfolder_spec = :plug_ins
  thin = runner.build_phases.find { |p| p.respond_to?(:name) && p.name.to_s == 'Thin Binary' }
  runner.build_phases.insert(thin ? runner.build_phases.index(thin) : runner.build_phases.length, embed)
end
build_file = embed.add_file_reference(extension.product_reference, true)
build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
runner.add_dependency(extension)
say 'embedded the extension into Runner (before "Thin Binary")'

# ---- 5. Link the plugins ----------------------------------------------------------------------
spm = runner.package_product_dependencies.find { |d| d.product_name == 'FlutterGeneratedPluginSwiftPackage' }
if spm
  dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dependency.product_name = 'FlutterGeneratedPluginSwiftPackage'
  extension.package_product_dependencies << dependency
  linked = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  linked.product_ref = dependency
  extension.frameworks_build_phase.files << linked
  say 'linked FlutterGeneratedPluginSwiftPackage into the extension (Swift Package Manager)'
else
  say 'Runner does not use Swift Package Manager for plugins: the extension is linked through the Podfile'
end

project.save

podfile_path = File.join(ios_dir, 'Podfile')
if File.exist?(podfile_path)
  podfile = File.read(podfile_path)
  if podfile.include?("target '#{name}'") || podfile.include?(%(target "#{name}"))
    say "Podfile already has a #{name} target"
  elsif (match = podfile.match(/^(\s*)flutter_install_all_ios_pods.*$/))
    indent = match[1][/[ \t]*\z/]
    block = "\n\n#{indent}target '#{name}' do\n#{indent}  inherit! :search_paths\n#{indent}end"
    FileUtils.cp(podfile_path, "#{podfile_path}.bak") unless File.exist?("#{podfile_path}.bak")
    File.write(podfile_path, podfile.sub(match[0]) { |m| m + block })
    say "added the #{name} target to the Podfile (backup: Podfile.bak); run `cd ios && pod install`"
  else
    say "Podfile has no flutter_install_all_ios_pods line: add `target '#{name}' do inherit! :search_paths end` inside target 'Runner' yourself"
  end
end

say 'done'
