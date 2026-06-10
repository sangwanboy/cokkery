#!/usr/bin/env ruby
# Wire the Epicure files into the Xcode project via the xcodeproj gem.
# Idempotent: skips anything already present.
require 'xcodeproj'

PROJECT = '/Users/tushar/CokkeryDev/coockery app.xcodeproj'
APP_DIR = 'coockery app'

proj = Xcodeproj::Project.open(PROJECT)

app  = proj.targets.find { |t| t.name == 'coockery app' }
test = proj.targets.find { |t| t.name == 'coockery appTests' }
abort 'missing app/test target' unless app && test

# --- locate groups ---
root_group = proj.main_group[APP_DIR] || proj.main_group
services   = root_group['Services']  || root_group.find_subpath('Services', true)
resources  = root_group['Resources'] || root_group.find_subpath('Resources', true)
tests_grp  = proj.main_group['coockery appTests'] || proj.main_group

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

puts 'Sources (app):'
ensure_file(services, 'EpicurePairingService.swift', app, :source)
ensure_file(services, 'EpicureGrounding.swift', app, :source)

puts 'Resources (app):'
ensure_file(resources, 'epicure.bin', app, :resource)
ensure_file(resources, 'epicure_index.json', app, :resource)

puts 'Tests:'
ensure_file(tests_grp, 'EpicureGroundingTests.swift', test, :source)

proj.save
puts 'Saved.'
