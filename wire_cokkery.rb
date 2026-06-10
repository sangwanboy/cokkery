#!/usr/bin/env ruby
# Generalized pbxproj wiring helper for Cokkery.
# Idempotent: re-running is a no-op (prints "already in" for existing entries).
# WP blocks are appended below, each guarded so re-running is idempotent.
require 'xcodeproj'

PROJECT = '/Users/tushar/CokkeryDev/coockery app.xcodeproj'
APP_DIR = 'coockery app'

proj = Xcodeproj::Project.open(PROJECT)
app  = proj.targets.find { |t| t.name == 'coockery app' }
test = proj.targets.find { |t| t.name == 'coockery appTests' }
abort 'missing app/test target' unless app && test

root_group = proj.main_group[APP_DIR] || proj.main_group
resources  = root_group['Resources']
services   = root_group['Services']
viewmodels = root_group['ViewModels']
tests_grp  = proj.main_group['coockery appTests']

# VERBATIM from wire_epicure.rb — dedups by display_name, adds to the correct
# build phase by kind (:source or :resource), prints "already in" on repeat.
def ensure_file(group, path, target, kind)
  name = File.basename(path)
  existing = group.files.find { |f| f.display_name == name }
  ref = existing || group.new_reference(path)
  already = target.send(kind == :resource ? :resources_build_phase : :source_build_phase)
                  .files_references.include?(ref)
  if already
    puts "  = #{name} (already in #{target.name})"
  else
    if kind == :resource
      target.resources_build_phase.add_file_reference(ref, true)
    else
      target.source_build_phase.add_file_reference(ref, true)
    end
    puts "  + #{name} -> #{target.name}"
  end
  ref
end

# Idempotent PBXGroup creation. 2nd arg is the on-disk path segment, so a bare
# basename passed to ensure_file resolves under the group's directory.
def ensure_group(parent, name)
  parent[name] || parent.new_group(name, name)
end

# Remove a file from a group AND its target build phases (used by WP9 deletions).
def remove_file(group, basename, *targets)
  ref = group.files.find { |f| f.display_name == basename }
  return puts("  ? #{basename} not present") unless ref
  targets.each do |t|
    [t.source_build_phase, t.resources_build_phase].each do |ph|
      ph.remove_file_reference(ref) if ph.files_references.include?(ref)
    end
  end
  ref.remove_from_project
  puts "  - #{basename} removed"
end

# --- WP blocks are appended below, each guarded so re-running is idempotent ---

proj.save
puts 'Saved.'
