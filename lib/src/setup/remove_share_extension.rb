# Undoes create_share_extension.rb. Run by `dart run flutter_sharing_intent:setup --undo` (never by
# hand), with the Ruby `xcodeproj` gem that CocoaPods installs.
#
#   ruby remove_share_extension.rb <ios dir> [--dry-run]
#
# It removes only what the setup added and keeps every other change made since:
#   1. the extension target (recognised by the comment in its ShareViewController.swift), its
#      embedding in Runner and its files; an edited folder is renamed to <name>.bak, not deleted
#   2. the App Group from Runner, unless it was there before or another target uses it
#   3. the extension's target in the Podfile
# A .bak copy made by the setup is deleted only when the undone file has the same content as it.
#
# Exit codes: 0 done or nothing to do, 1 error, 3 cannot run (the gem is missing),
#             4 there is a Share Extension the setup did not create; it was left untouched.

begin
  require 'xcodeproj'
rescue LoadError
  warn 'The Ruby gem "xcodeproj" is not installed (it comes with CocoaPods).'
  exit 3
end
require 'fileutils'
require 'tmpdir'
require_relative 'share_extension_files'

ios_dir = ARGV[0]
dry_run = ARGV.include?('--dry-run')

def say(message)
  puts "  - #{message}"
end

def fail!(message)
  warn "  ! #{message}"
  exit 1
end

fail!('usage: remove_share_extension.rb <ios dir> [--dry-run]') if ios_dir.nil?
project_path = File.join(ios_dir, 'Runner.xcodeproj')
fail!("#{project_path} not found (is this the app's ios directory?)") unless File.directory?(project_path)

project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |t| t.name == 'Runner' }
fail!('no target named "Runner" in the project') if runner.nil?

def setting(target, key)
  values = target.build_configurations.map { |c| c.build_settings[key] }
  value = values.compact.first
  value.is_a?(Array) ? value.join(' ') : value
end

# ---- Find the extension the setup created -----------------------------------------------------
# The folder comes from INFOPLIST_FILE ("ShareExtension/Info.plist"). The setup only makes plain
# letters-and-digits folder names, so anything else is not ours (and is never deleted).
def extension_folder(target)
  folder = File.dirname(setting(target, 'INFOPLIST_FILE').to_s)
  folder if folder =~ /\A[A-Za-z][A-Za-z0-9]*\z/
end

def controller_source(ios_dir, folder)
  path = File.join(ios_dir, folder, 'ShareViewController.swift')
  File.exist?(path) ? File.read(path) : ''
end

extensions = project.targets.select { |t| t.respond_to?(:product_type) && t.product_type == APP_EXTENSION_TYPE }
extension = extensions.find do |t|
  folder = extension_folder(t)
  folder && controller_source(ios_dir, folder).include?(CREATED_BY_SETUP)
end
if extension.nil?
  if extensions.empty?
    say 'the project has no Share Extension: nothing to remove'
    exit 0
  end
  say "left #{extensions.map(&:name).join(', ')} untouched: not created by this setup"
  say "(the setup recognises its own by the \"Created by\" comment in ShareViewController.swift)"
  exit 4
end

name = extension.name
folder = extension_folder(extension)
extension_dir = File.join(ios_dir, folder)
group_id = "group.#{setting(extension, 'PRODUCT_BUNDLE_IDENTIFIER').to_s.delete_suffix(".#{folder}")}"

def read_groups(path)
  return [] unless File.exist?(path)

  Array(Xcodeproj::Plist.read_from_path(path)[APP_GROUPS_KEY])
end

# ---- Plan -------------------------------------------------------------------------------------
# The folder is deleted only when it is exactly what the setup wrote.
expected = ['Info.plist', 'ShareViewController.swift', "#{folder}.entitlements"].sort
pristine = (Dir.children(extension_dir) - ['.DS_Store']).sort == expected &&
           File.read(File.join(extension_dir, 'ShareViewController.swift')) == share_view_controller_source &&
           File.read(File.join(extension_dir, 'Info.plist')) == share_extension_info_plist &&
           Xcodeproj::Plist.read_from_path(File.join(extension_dir, "#{folder}.entitlements")) == { APP_GROUPS_KEY => [group_id] }
kept_dir = "#{extension_dir}.bak"
fail!("#{kept_dir} already exists; move or delete it first (nothing was changed)") if !pristine && File.exist?(kept_dir)

runner_entitlements = setting(runner, 'CODE_SIGN_ENTITLEMENTS')
entitlements_path = runner_entitlements && File.join(ios_dir, runner_entitlements)
entitlements_backup = "#{entitlements_path}.bak"
other_user = project.targets.find do |t|
  next if t == extension || t == runner || !t.respond_to?(:build_configurations)

  file = setting(t, 'CODE_SIGN_ENTITLEMENTS')
  file && read_groups(File.join(ios_dir, file)).include?(group_id)
end
group_reason =
  if entitlements_path.nil? || !read_groups(entitlements_path).include?(group_id)
    'Runner does not use it'
  elsif other_user
    "#{other_user.name} uses it too"
  elsif File.exist?(entitlements_backup) && read_groups(entitlements_backup).include?(group_id)
    'Runner already had it before the setup'
  end

podfile_path = File.join(ios_dir, 'Podfile')
podfile = File.exist?(podfile_path) ? File.binread(podfile_path).force_encoding('UTF-8') : ''
pod_block = /(?:\r?\n){1,2}[ \t]*target '#{Regexp.escape(name)}' do\r?\n[ \t]*inherit! :search_paths\r?\n[ \t]*end(?=\r?\n|\z)/
pod_state = if podfile =~ pod_block then :ours
            elsif podfile =~ /target\s+['"]#{Regexp.escape(name)}['"]/ then :edited
            end

if dry_run
  say "would remove target #{name} and its embedding in Runner"
  say pristine ? "would delete #{extension_dir} (unchanged since the setup)" : "would rename #{extension_dir} to #{folder}.bak (it has your changes)"
  say group_reason ? "would leave the App Group #{group_id}: #{group_reason}" : "would remove the App Group #{group_id} from Runner"
  say "would remove the #{name} target from the Podfile" if pod_state == :ours
  say "the #{name} target in the Podfile was edited: remove it yourself" if pod_state == :edited
  say 'dry run: no file was written'
  exit 0
end

# ---- 1. Target, embedding, references ---------------------------------------------------------
# Files that may be left without a user: the target's frameworks (Foundation.framework,
# Pods_*.framework) and the xcconfig files `pod install` adds for it.
orphans = extension.frameworks_build_phases.files.map(&:file_ref)
orphans += project.files.select { |f| f.path.to_s =~ %r{/Pods-(Runner-)?#{Regexp.escape(name)}/} }
orphans = orphans.compact.uniq

product = extension.product_reference
runner.dependencies.select { |d| d.target == extension }.each do |dependency|
  dependency.target_proxy&.remove_from_project
  dependency.remove_from_project
end
runner.copy_files_build_phases.each do |phase|
  ours = phase.files.select { |f| f.file_ref == product }
  next if ours.empty?

  ours.each(&:remove_from_project)
  phase.remove_from_project if phase.files.empty? && phase.name == 'Embed Foundation Extensions'
end
extension.build_phases.to_a.each do |phase|
  phase.files.to_a.each(&:remove_from_project)
  phase.remove_from_project
end
extension.package_product_dependencies.to_a.each(&:remove_from_project)
extension.build_configuration_list.build_configurations.to_a.each(&:remove_from_project)
extension.build_configuration_list.remove_from_project
project.root_object.attributes['TargetAttributes']&.delete(extension.uuid)
extension.remove_from_project
product&.remove_from_project

file_group = project.main_group.children.find { |c| c.respond_to?(:children) && c.path == folder }
if file_group
  file_group.recursive_children.reverse_each(&:remove_from_project)
  file_group.remove_from_project
end
# Looked up here and not with `referrers`: xcodeproj drops equal-looking referrers together, so
# another target that links the same framework would be missed.
in_use = project.objects.flat_map do |object|
  case object
  when Xcodeproj::Project::Object::PBXBuildFile then [object.file_ref&.uuid]
  when Xcodeproj::Project::Object::XCBuildConfiguration then [object.base_configuration_reference&.uuid]
  else []
  end
end
orphans.each do |ref|
  next if in_use.include?(ref.uuid)

  parent = ref.parent
  ref.remove_from_project
  while parent.is_a?(Xcodeproj::Project::Object::PBXGroup) && parent != project.main_group &&
        parent.children.empty? && %w[iOS Frameworks].include?(parent.display_name)
    empty = parent
    parent = empty.parent
    empty.remove_from_project
  end
end

# ---- 2. App Group -----------------------------------------------------------------------------
delete_entitlements = false
entitlements = nil
if group_reason.nil?
  entitlements = Xcodeproj::Plist.read_from_path(entitlements_path)
  groups = entitlements[APP_GROUPS_KEY] - [group_id]
  groups.empty? ? entitlements.delete(APP_GROUPS_KEY) : entitlements[APP_GROUPS_KEY] = groups
  # Empty, and no backup: the setup created the file, so the file and its setting go too.
  if entitlements.empty? && !File.exist?(entitlements_backup)
    delete_entitlements = true
    runner.build_configurations.each do |c|
      c.build_settings.delete('CODE_SIGN_ENTITLEMENTS') if c.build_settings['CODE_SIGN_ENTITLEMENTS'] == runner_entitlements
    end
    project.files.select { |f| f.real_path.to_s == File.expand_path(entitlements_path) }.each(&:remove_from_project)
  end
end

project.save

# ---- Write the files --------------------------------------------------------------------------
if pristine
  FileUtils.rm_r(extension_dir)
  say "removed target #{name}, its embedding in Runner and the #{folder} folder"
else
  FileUtils.mv(extension_dir, kept_dir)
  say "removed target #{name} and its embedding in Runner"
  say "kept your changed extension files in #{kept_dir}"
end

if group_reason
  say "left the App Group #{group_id}: #{group_reason}"
  if entitlements_path && File.exist?(entitlements_backup) && File.exist?(entitlements_path) &&
     File.binread(entitlements_backup) == File.binread(entitlements_path)
    File.delete(entitlements_backup)
  end
elsif delete_entitlements
  File.delete(entitlements_path)
  say "removed the App Groups capability from Runner (and #{runner_entitlements}, which the setup created)"
else
  if File.exist?(entitlements_backup) && Xcodeproj::Plist.read_from_path(entitlements_backup) == entitlements
    FileUtils.mv(entitlements_backup, entitlements_path)
  else
    Xcodeproj::Plist.write_to_path(entitlements, entitlements_path)
  end
  say "removed the App Group #{group_id} from #{runner_entitlements}"
end

# The backup is the same project written by Xcode or Flutter: put its exact text back.
pbxproj = File.join(project_path, 'project.pbxproj')
if File.exist?("#{pbxproj}.bak")
  same = Dir.mktmpdir do |dir|
    copy = File.join(dir, 'Runner.xcodeproj')
    FileUtils.mkdir_p(copy)
    FileUtils.cp("#{pbxproj}.bak", File.join(copy, 'project.pbxproj'))
    Xcodeproj::Project.open(copy).to_hash == Xcodeproj::Project.open(project_path).to_hash
  end
  if same
    FileUtils.mv("#{pbxproj}.bak", pbxproj)
    say 'project.pbxproj is back to what it was before the setup'
  else
    say "project.pbxproj has other changes since the setup, which were kept (backup from before it: #{pbxproj}.bak)"
  end
end

# ---- 3. Podfile -------------------------------------------------------------------------------
case pod_state
when :ours
  podfile = podfile.sub(pod_block, '')
  File.binwrite(podfile_path, podfile)
  backup = "#{podfile_path}.bak"
  File.delete(backup) if File.exist?(backup) && File.binread(backup) == podfile.b
  say "removed the #{name} target from the Podfile; run `cd ios && pod install`"
when :edited
  say "the #{name} target in the Podfile was edited: remove it yourself, then run `cd ios && pod install`"
end

say 'run `flutter clean` before the next iOS build: Xcode keeps the old extension in build/ otherwise'
say 'done'
