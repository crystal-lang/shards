require "./command"
require "json"

module Shards
  module Commands
    class Outdated < Command
      record Entry, name : String, installed : String, available : String?, latest : String?

      @prereleases = false
      @format : String?

      @up_to_date = true
      @output = IO::Memory.new
      @entries = [] of Entry

      def run(@prereleases = false, @format = nil)
        check_symlink_privilege

        unless has_dependencies?
          print_json if json?
          return
        end

        Log.info { "Resolving dependencies" }

        solver = MolinilloSolver.new(spec, override, prereleases: @prereleases)
        solver.prepare(development: Shards.with_development?)

        packages = handle_resolver_errors { solver.solve }
        packages.each { |package| analyze(package) }

        if json?
          print_json
        elsif @up_to_date
          Log.info { "Dependencies are up to date!" }
        else
          @output.rewind
          Log.warn { "Outdated dependencies:" }
          puts @output.to_s
        end
      end

      private def json?
        @format == "json"
      end

      private def print_json
        output = JSON.build do |json|
          json.object do
            json.field "outdated" do
              json.array do
                @entries.each do |entry|
                  json.object do
                    json.field "name", entry.name
                    json.field "installed", entry.installed
                    json.field "available", entry.available if entry.available
                    json.field "latest", entry.latest if entry.latest
                  end
                end
              end
            end
          end
        end
        puts output
      end

      private def analyze(package)
        unless installed_dep = Shards.info.installed[package.name]?
          Log.warn { "#{package.name}: not installed" }
          return
        end

        if installed_dep.resolver != package.resolver
          raise LockConflict.new("#{package.name} source changed")
        end

        resolver = package.resolver
        installed = installed_dep.version
        dependency = dependency_by_name package.name

        if dependency && !dependency.matches?(installed)
          raise LockConflict.new("#{package.name} requirements changed")
        end

        releases =
          if @prereleases
            resolver.available_releases
          else
            Versions.without_prereleases(resolver.available_releases)
          end
        releases = Versions.sort(releases)
        latest_release = releases.first?

        available_version = package.version

        requirement = dependency.try(&.requirement)
        case requirement
        when GitBranchRef, GitHeadRef
          requirement_branch = requirement
        else
          requirement_branch = nil
        end

        latest_ref_version = resolver.latest_version_for_ref(requirement_branch)

        if installed == latest_ref_version
          # If branch HEAD is installed, it is automatically the most recent for
          # that requirement.
          # We still need to check if a tagged release with a higher version
          # is available.
          if latest_release
            return if Versions.compare(installed, latest_release) <= 0
          else
            return
          end
        end

        case requirement
        when GitBranchRef, GitHeadRef
          # On branch requirement that branch's HEAD should be reported as
          # available version
          available_version = latest_ref_version
        when GitTagRef, GitCommitRef
          # TODO: Check if pinned commit is an ancestor of HEAD
        else
          # already the latest version?
          return if latest_release == installed
        end

        @up_to_date = false

        installed_reported = resolver.report_version(installed)
        available_reported = installed == available_version ? nil : resolver.report_version(available_version)
        latest_reported = if latest_release && Versions.compare(latest_release, available_version) < 0
                            resolver.report_version(latest_release)
                          end

        @entries << Entry.new(package.name, installed_reported, available_reported, latest_reported)

        @output << "  * " << package.name
        @output << " (installed: " << installed_reported

        @output << ", available: " << available_reported if available_reported

        # also report latest version:
        @output << ", latest: " << latest_reported if latest_reported

        @output.puts ')'
      end

      # FIXME: duplicates Check#has_dependencies?
      private def has_dependencies?
        !spec.dependencies.empty? || (Shards.with_development? && !spec.development_dependencies.empty?)
      end

      private def dependency_by_name(name : String)
        override.try(&.dependencies.find { |o| o.name == name }) ||
          spec.dependencies.find { |o| o.name == name } ||
          spec.development_dependencies.find { |o| o.name == name }
      end
    end
  end
end
