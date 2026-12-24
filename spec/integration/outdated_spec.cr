require "./spec_helper"
require "json"

describe "outdated" do
  it "up to date" do
    with_shard({dependencies: {web: "*"}}) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("I: Dependencies are up to date!")
    end
  end

  it "not latest version" do
    with_shard({dependencies: {orm: "*"}}, {orm: "0.3.1"}) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * orm (installed: 0.3.1, available: 0.5.0)")
    end
  end

  it "no releases" do
    commit = git_commits("missing").first
    with_shard({dependencies: {missing: "*"}}, {missing: "0.1.0+git.commit.#{commit}"}) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("I: Dependencies are up to date!")
    end
  end

  it "available version matching pessimistic operator" do
    with_shard({dependencies: {orm: "~> 0.3.0"}}, {orm: "0.3.1"}) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * orm (installed: 0.3.1, available: 0.3.2, latest: 0.5.0)")
    end
  end

  it "reports new prerelease" do
    with_shard({dependencies: {unstable: "0.3.0.alpha"}}) do
      run "shards install"
    end
    with_shard({dependencies: {unstable: "~> 0.3.0.alpha"}}) do
      stdout = run "shards outdated --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * unstable (installed: 0.3.0.alpha, available: 0.3.0.beta)")
    end
  end

  it "won't report prereleases by default" do
    with_shard({dependencies: {preview: "*"}}, {preview: "0.2.0"}) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * preview (installed: 0.2.0, available: 0.3.0)")
    end
  end

  it "reports prereleases when asked" do
    with_shard({dependencies: {preview: "*"}}, {preview: "0.2.0"}) do
      run "shards install"

      stdout = run "shards outdated --pre --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * preview (installed: 0.2.0, available: 0.4.0.a)")
    end
  end

  it "fails when source has changed" do
    with_shard({dependencies: {awesome: "0.1.0"}}) do
      run "shards install"
    end

    with_shard({dependencies: {awesome: {git: git_url(:forked_awesome)}}}) do
      ex = expect_raises(FailedCommand) { run "shards outdated --no-color" }
      ex.stderr.should contain("Outdated shard.lock (awesome source changed)")
    end
  end

  it "fails when requirements would require an update" do
    with_shard({dependencies: {awesome: "0.1.0"}}) do
      run "shards install"
    end

    with_shard({dependencies: {awesome: "0.2.0"}}) do
      ex = expect_raises(FailedCommand) { run "shards outdated --no-color" }
      ex.stderr.should contain("Outdated shard.lock (awesome requirements changed)")
    end
  end

  it "fails when requirements would require an update due to override" do
    metadata = {dependencies: {awesome: "0.1.0"}}

    with_shard(metadata) do
      run "shards install"
    end

    override = {dependencies: {awesome: "0.2.0"}}

    with_shard(metadata, nil, override) do
      ex = expect_raises(FailedCommand) { run "shards outdated --no-color" }
      ex.stderr.should contain("Outdated shard.lock (awesome requirements changed)")
    end
  end

  it "not latest version in override (same source)" do
    metadata = {dependencies: {awesome: "0.1.0"}}
    lock = {awesome: "0.1.0"}
    override = {dependencies: {awesome: "*"}}

    with_shard(metadata, lock, override) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * awesome (installed: 0.1.0, available: 0.3.0)")
    end
  end

  it "not latest version in override (different source)" do
    metadata = {dependencies: {awesome: "0.1.0"}}
    lock = {awesome: {version: "0.1.0", git: git_url(:forked_awesome)}}
    override = {dependencies: {awesome: {git: git_url(:forked_awesome)}}}

    with_shard(metadata, lock, override) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * awesome (installed: 0.1.0, available: 0.2.0)")
    end
  end

  it "up to date in override" do
    metadata = {dependencies: {awesome: "0.1.0"}}
    lock = {awesome: {version: "0.2.0", git: git_url(:forked_awesome)}}
    override = {dependencies: {awesome: {git: git_url(:forked_awesome)}}}

    with_shard(metadata, lock, override) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("I: Dependencies are up to date!")
    end
  end

  it "up to date with path dependency" do
    with_shard({dependencies: {foo: {path: rel_path(:foo)}}}) do
      run "shards install"

      stdout = run "shards outdated --no-color"
      stdout.should contain("I: Dependencies are up to date!")
    end
  end

  it "not latest version with path dependency" do
    create_path_repository "bumped", "0.1.0"

    with_shard({dependencies: {bumped: {path: rel_path(:bumped)}}}) do
      run "shards install"
      create_shard "bumped", "0.2.0"

      stdout = run "shards outdated --no-color"
      stdout.should contain("W: Outdated dependencies:")
      stdout.should contain("  * bumped (installed: 0.1.0 at #{rel_path(:bumped)}, available: 0.2.0 at #{rel_path(:bumped)})")
    end
  end

  describe "non-release" do
    describe "without releases" do
      it "latest any" do
        with_shard({dependencies: {missing: "*"}}, {missing: "0.1.0+git.commit.#{git_commits("missing").first}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("I: Dependencies are up to date!")
        end
      end

      it "latest branch" do
        with_shard({dependencies: {missing: {git: git_url("missing"), branch: "master"}}}, {missing: "0.1.0+git.commit.#{git_commits("missing").first}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("I: Dependencies are up to date!")
        end
      end

      it "latest commit" do
        with_shard({dependencies: {missing: {git: git_url("missing"), commit: git_commits("missing").first}}}, {missing: "0.1.0+git.commit.#{git_commits("missing").first}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("I: Dependencies are up to date!")
        end
      end

      it "outdated any" do
        commits = git_commits("inprogress")
        with_shard({dependencies: {inprogress: "*"}}, {inprogress: "0.1.0+git.commit.#{commits[1]}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("W: Outdated dependencies:")
          stdout.should contain("  * inprogress (installed: 0.1.0 at #{commits[1][0..6]}, available: 0.1.0 at #{commits.first[0..6]})")
        end
      end

      it "outdated branch" do
        commits = git_commits("inprogress")
        with_shard({dependencies: {inprogress: {git: git_url("inprogress"), branch: "master"}}}, {inprogress: "0.1.0+git.commit.#{commits[1]}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("W: Outdated dependencies:")
          stdout.should contain("  * inprogress (installed: 0.1.0 at #{commits[1][0..6]}, available: 0.1.0 at #{commits.first[0..6]})")
        end
      end

      it "outdated commit" do
        commits = git_commits("inprogress")
        with_shard({dependencies: {inprogress: {git: git_url("inprogress"), commit: commits[1]}}}, {inprogress: "0.1.0+git.commit.#{commits[1]}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("W: Outdated dependencies:")
          stdout.should contain("  * inprogress (installed: 0.1.0 at #{commits[1][0..6]}")
          # TODO: commit
          # stdout.should contain("  * inprogress (installed: 0.1.0 at #{commits[1][0..6]}, available: 0.1.0 at #{commits.first[0..6]})")
        end
      end
    end

    describe "with previous releases" do
      it "outdated any" do
        commits = git_commits("heading")
        with_shard({dependencies: {heading: "*"}}, {heading: "0.1.0+git.commit.#{commits[1]}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("W: Outdated dependencies:")
          stdout.should contain("  * heading (installed: 0.1.0 at #{commits[1][0..6]}, available: 0.1.0)")
          # TODO: stdout.should contain("  * heading (installed: 0.1.0 at #{commits[1][0..6]}, available: 0.1.0 at #{commits.first[0..6]})")
        end
      end

      it "latest any" do
        commits = git_commits("heading")
        with_shard({dependencies: {heading: "*"}}, {heading: "0.1.0+git.commit.#{commits.first}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("I: Dependencies are up to date!")
        end
      end

      it "latest branch" do
        commits = git_commits("heading")
        with_shard({dependencies: {heading: {git: git_url("heading"), branch: "master"}}}, {heading: "0.1.0+git.commit.#{commits.first}"}) do
          run "shards install"

          stdout = run "shards outdated --no-color"
          stdout.should contain("I: Dependencies are up to date!")
        end
      end
    end

    it "outdated any with new release" do
      commits = git_commits("release_hist")
      with_shard({dependencies: {release_hist: "*"}}, {release_hist: "0.1.0+git.commit.#{commits[1]}"}) do
        run "shards install"

        stdout = run "shards outdated --no-color"
        stdout.should contain("W: Outdated dependencies:")
        stdout.should contain("  * release_hist (installed: 0.1.0 at #{commits[1][0..6]}, available: 0.2.0)")
      end
    end

    it "outdated branch without new release" do
      installed_commit = git_commits("branched", "feature")[1]
      branch_head = git_commits("branched", "feature").first
      with_shard({dependencies: {branched: {git: git_url("branched"), branch: "feature"}}}, {branched: "0.1.0+git.commit.#{installed_commit}"}) do
        run "shards install"

        stdout = run "shards outdated --no-color"
        stdout.should contain("W: Outdated dependencies:")
        stdout.should contain("  * branched (installed: 0.1.0 at #{installed_commit[0..6]}, available: 0.1.0 at #{branch_head[0..6]}, latest: 0.2.0)")
      end
    end

    it "latest branch with release on HEAD" do
      branch_head = git_commits("branched", "feature").first
      with_shard({dependencies: {branched: {git: git_url("branched"), branch: "feature"}}}, {branched: "0.1.0+git.commit.#{branch_head}"}) do
        run "shards install"

        stdout = run "shards outdated --no-color"
        stdout.should contain("W: Outdated dependencies:")
        stdout.should contain("  * branched (installed: 0.1.0 at #{branch_head[0..6]}, latest: 0.2.0)")
      end
    end
  end

  describe "JSON output" do
    it "up to date" do
      with_shard({dependencies: {web: "*"}}) do
        run "shards install"

        stdout, stderr = run_streams("shards outdated --format=json")
        JSON.parse(stdout)["outdated"].as_a.should be_empty
        stderr.should_not contain("outdated")
      end
    end

    it "not latest version" do
      with_shard({dependencies: {orm: "*"}}, {orm: "0.3.1"}) do
        run "shards install"

        stdout, _stderr = run_streams("shards outdated --format=json")
        entry = JSON.parse(stdout)["outdated"].as_a.first
        entry["name"].as_s.should eq("orm")
        entry["installed"].as_s.should eq("0.3.1")
        entry["available"].as_s.should eq("0.5.0")
        entry.as_h.has_key?("latest").should be_false
      end
    end

    it "available version matching pessimistic operator" do
      with_shard({dependencies: {orm: "~> 0.3.0"}}, {orm: "0.3.1"}) do
        run "shards install"

        stdout, _stderr = run_streams("shards outdated --format=json")
        entry = JSON.parse(stdout)["outdated"].as_a.first
        entry["name"].as_s.should eq("orm")
        entry["available"].as_s.should eq("0.3.2")
        entry["latest"].as_s.should eq("0.5.0")
      end
    end

    it "supports --json shorthand and --format json" do
      with_shard({dependencies: {orm: "*"}}, {orm: "0.3.1"}) do
        run "shards install"

        stdout, _stderr = run_streams("shards outdated --json")
        JSON.parse(stdout)["outdated"].as_a.first["name"].as_s.should eq("orm")

        stdout, _stderr = run_streams("shards outdated --format json")
        JSON.parse(stdout)["outdated"].as_a.first["name"].as_s.should eq("orm")
      end
    end

    it "reports prereleases when asked" do
      with_shard({dependencies: {preview: "*"}}, {preview: "0.2.0"}) do
        run "shards install"

        stdout, _stderr = run_streams("shards outdated --pre --format=json")
        JSON.parse(stdout)["outdated"].as_a.first["available"].as_s.should eq("0.4.0.a")
      end
    end

    it "not latest version with path dependency" do
      create_path_repository "bumped", "0.1.0"

      with_shard({dependencies: {bumped: {path: rel_path(:bumped)}}}) do
        run "shards install"
        create_shard "bumped", "0.2.0"

        stdout, _stderr = run_streams("shards outdated --format=json")
        entry = JSON.parse(stdout)["outdated"].as_a.first
        entry["installed"].as_s.should eq("0.1.0 at #{rel_path(:bumped)}")
        entry["available"].as_s.should eq("0.2.0 at #{rel_path(:bumped)}")
      end
    end

    it "branch head with only latest" do
      branch_head = git_commits("branched", "feature").first
      with_shard({dependencies: {branched: {git: git_url("branched"), branch: "feature"}}}, {branched: "0.1.0+git.commit.#{branch_head}"}) do
        run "shards install"

        stdout, _stderr = run_streams("shards outdated --format=json")
        entry = JSON.parse(stdout)["outdated"].as_a.first
        entry.as_h.has_key?("available").should be_false
        entry["latest"].as_s.should eq("0.2.0")
      end
    end

    it "fails with unknown format" do
      with_shard({dependencies: {web: "*"}}) do
        ex = expect_raises(FailedCommand) { run "shards outdated --format=yaml" }
        ex.stdout.should eq("")
        ex.stderr.should contain("Invalid format 'yaml': expected 'json'")
      end
    end

    it "fails with missing format value" do
      with_shard({dependencies: {web: "*"}}) do
        ex = expect_raises(FailedCommand) { run "shards outdated --format" }
        ex.stdout.should eq("")
        ex.stderr.should contain("Missing value for --format: expected 'json'")
      end
    end
  end
end
