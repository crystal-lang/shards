require "./spec_helper"
require "../../src/override"
require "../../src/molinillo_solver"

describe Shards::MolinilloSolver do
  {% for ref in [:branch, :tag, :commit] %}
    {% for reverse_order in [false, true] %}
      it "resolves a {{ref.id}} together with a transitive version requirement (reverse order: {{reverse_order}})" do
        create_git_repository "library", "1.0.0", "2.0.0"
        create_git_repository "consumer"
        create_git_release "consumer", "0.1.0", {
          dependencies: {library: {git: git_url("library"), version: ">= 1.0.0"}},
        }
        revision = git_commits("library").first
        ref = {{ref == :branch ? "master" : ref == :tag ? "v2.0.0" : "revision".id}}
        dependencies = {
          library:  {git: git_url("library"), {{ref.id}}: ref},
          consumer: {git: git_url("consumer")},
        }.to_a
        dependencies.reverse! if {{reverse_order}}

        packages = solve_ref_dependencies(dependencies.to_h)

        packages.find { |package| package.name == "library" }.not_nil!.version.should eq(
          Shards::Version.new("2.0.0+git.commit.#{revision}")
        )
      end
    {% end %}
  {% end %}

  it "resolves an untagged commit together with an exact version requirement" do
    create_git_repository "library", "1.0.0"
    create_git_version_commit "library", "2.0.0"
    create_git_repository "consumer"
    create_git_release "consumer", "0.1.0", {
      dependencies: {library: {git: git_url("library"), version: "2.0.0"}},
    }
    revision = git_commits("library").first

    packages = solve_ref_dependencies({
      consumer: {git: git_url("consumer")},
      library:  {git: git_url("library"), commit: revision[0, 8]},
    })

    packages.find { |package| package.name == "library" }.not_nil!.version.should eq(
      Shards::Version.new("2.0.0+git.commit.#{revision}")
    )
  end

  it "rejects a ref whose declared version does not satisfy the version requirement" do
    create_git_repository "library", "1.0.0", "2.0.0"
    create_git_repository "consumer"
    create_git_release "consumer", "0.1.0", {
      dependencies: {library: {git: git_url("library"), version: "< 2.0.0"}},
    }

    expect_raises(Molinillo::VersionConflict) do
      solve_ref_dependencies({
        library:  {git: git_url("library"), branch: "master"},
        consumer: {git: git_url("consumer")},
      })
    end
  end

  it "rejects conflicting commits even when they declare the same version" do
    create_git_repository "library", "1.0.0"
    first_revision = git_commits("library").first
    create_git_commit "library"
    create_git_repository "consumer"
    create_git_release "consumer", "0.1.0", {
      dependencies: {library: {git: git_url("library"), commit: first_revision}},
    }

    expect_raises(Molinillo::VersionConflict) do
      solve_ref_dependencies({
        library:  {git: git_url("library"), commit: git_commits("library").first},
        consumer: {git: git_url("consumer")},
      })
    end
  end

  it "keeps a locked branch commit that satisfies a transitive version requirement" do
    create_git_repository "library", "1.0.0"
    revision = git_commits("library").first
    create_git_version_commit "library", "2.0.0"
    create_git_repository "consumer"
    create_git_release "consumer", "0.1.0", {
      dependencies: {library: {git: git_url("library"), version: ">= 1.0.0"}},
    }
    spec = Shards::Spec.from_yaml({
      name: "test", version: "0.1.0", dependencies: {
        library:  {git: git_url("library"), branch: "master"},
        consumer: {git: git_url("consumer")},
      },
    }.to_yaml)
    solver = Shards::MolinilloSolver.new(spec)
    solver.prepare
    solver.locks = [Shards::Package.new(
      "library", spec.dependencies.find { |dependency| dependency.name == "library" }.not_nil!.resolver,
      Shards::Version.new("1.0.0+git.commit.#{revision}")
    )]

    solver.solve.find { |package| package.name == "library" }.not_nil!.version.should eq(
      Shards::Version.new("1.0.0+git.commit.#{revision}")
    )
  end

  it "does not select an unused ref after backtracking to another release" do
    create_git_repository "library", "1.0.0"
    create_git_version_commit "library", "2.0.0"
    create_git_repository "consumer"
    create_git_release "consumer", "1.0.0"
    create_git_release "consumer", "2.0.0", {
      dependencies: {
        library: {git: git_url("library"), branch: "master"},
        missing: {git: git_url("missing"), version: ">= 2.0.0"},
      },
    }
    create_git_repository "missing", "1.0.0"

    packages = solve_ref_dependencies({
      consumer: {git: git_url("consumer")},
      library:  {git: git_url("library"), version: ">= 1.0.0"},
    })

    packages.find { |package| package.name == "consumer" }.not_nil!.version.should eq(Shards::Version.new("1.0.0"))
    packages.find { |package| package.name == "library" }.not_nil!.version.should eq(Shards::Version.new("1.0.0"))
  end

  it "does not use development refs in production or retain them between solves" do
    create_git_repository "library", "1.0.0"
    create_git_version_commit "library", "2.0.0"
    create_git_repository "consumer"
    create_git_release "consumer", "0.1.0", {
      dependencies: {library: {git: git_url("library"), version: ">= 1.0.0"}},
    }
    revision = git_commits("library").first
    spec = Shards::Spec.from_yaml({
      name: "test", version: "0.1.0",
      dependencies: {consumer: {git: git_url("consumer")}},
      development_dependencies: {library: {git: git_url("library"), branch: "master"}},
    }.to_yaml)
    solver = Shards::MolinilloSolver.new(spec)
    solver.prepare
    solver.solve.find { |package| package.name == "library" }.not_nil!.version.should eq(
      Shards::Version.new("2.0.0+git.commit.#{revision}")
    )

    solver.prepare(development: false)
    solver.solve.find { |package| package.name == "library" }.not_nil!.version.should eq(Shards::Version.new("1.0.0"))
  end

  it "keeps prereleases out of range-only searches" do
    create_git_repository "library", "1.0.0", "2.0.0.beta"
    create_git_version_commit "library", "3.0.0"

    packages = solve_ref_dependencies({library: {git: git_url("library"), version: ">= 1.0.0"}})

    packages.find { |package| package.name == "library" }.not_nil!.version.should eq(Shards::Version.new("1.0.0"))
  end
end

private def solve_ref_dependencies(dependencies)
  spec = Shards::Spec.from_yaml({name: "test", version: "0.1.0", dependencies: dependencies}.to_yaml)
  solver = Shards::MolinilloSolver.new(spec)
  solver.prepare
  solver.solve
end
