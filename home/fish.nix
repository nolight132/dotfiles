{ ... }:

{
  programs.fish = {
    enable = true;

    shellAliases = {
      cat = "bat";
      ls = "nls";
      zed = "zeditor .";
      files = "nautilus .";
      nix-update = "nrs --update";
    };

    functions = {
      docker = ''
        if not systemctl is-active --quiet docker.service
            systemctl is-active --quiet docker.socket
            or sudo systemctl start docker.socket
        end

        command docker $argv
      '';

      run = ''
        command nix run "nixpkgs#$argv[1]" -- $argv[2..]
      '';

      nrs = ''
        nh os switch ~/Dotfiles -H desktop $argv
        or return

        systemctl --user daemon-reload
        systemctl --user restart vicinae.service
      '';

      __nu_tab = {
        description = "Nu-like Tab: accept history suggestion else show completions";
        body = ''
          if commandline --showing-suggestion
              commandline -f accept-autosuggestion
          else
              __nu_complete_menu
          end
        '';
      };

      __nu_shift_tab = {
        description = "Nu-like Shift-Tab: show full completion list";
        body = "__nu_complete_menu";
      };

      fish_user_key_bindings = ''
        bind \t __nu_tab
        bind -M insert \t __nu_tab
        bind -M visual \t __nu_tab
        bind -M replace \t __nu_tab

        bind shift-tab __nu_shift_tab
        bind -M insert shift-tab __nu_shift_tab
        bind -M visual shift-tab __nu_shift_tab
        bind -M replace shift-tab __nu_shift_tab
        bind \e\[Z __nu_shift_tab
        bind -M insert \e\[Z __nu_shift_tab
        bind -M visual \e\[Z __nu_shift_tab
        bind -M replace \e\[Z __nu_shift_tab
      '';
    };

    interactiveShellInit = ''
      set -g fish_greeting ""

      if isatty stdout
          fish_vi_key_bindings
          fish_user_key_bindings

          set -g fish_cursor_default block
          set -g fish_cursor_insert line
          set -g fish_cursor_replace_one line
          set -g fish_cursor_visual block
          set -g fish_cursor_external line
      end

      set -g fish_pager_color_background normal
      set -g fish_pager_color_completion cdd6f4
      set -g fish_pager_color_description f9e2af
      set -g fish_pager_color_prefix --bold cdd6f4
      set -g fish_pager_color_progress 6c7086
      set -g fish_pager_color_secondary 7f849c
      set -g fish_pager_color_secondary_background normal
      set -g fish_pager_color_selected_background --background=585b70
      set -g fish_pager_color_selected_completion --bold f5f5f5
      set -g fish_pager_color_selected_description --bold f5f5f5

      set -g fish_color_autosuggestion 6c7086

      for f in $HOME/.secret.fish $HOME/.env.fish $HOME/.config/fish/local.fish
          if test -f $f
              source $f
          end
      end

      set -g __hm_generation (path resolve ~/.local/state/home-manager/gcroots/current-home)

      # Replaces an idle shell with a fresh one once a switch activates a new home-manager
      # generation, so functions and aliases loaded from the old one stop shadowing the new.
      # A shell with background jobs keeps running and reloads at the first prompt without them.
      function __reload_after_switch --on-event fish_prompt
          test (path resolve ~/.local/state/home-manager/gcroots/current-home) = "$__hm_generation"
          and return

          jobs -q
          or exec fish
      end
    '';

    shellInitLast = ''
      if status is-interactive; and isatty stdout
        if command -sq tmux; and not set -q TMUX
          if not set -q SSH_CONNECTION; and not set -q SSH_CLIENT
            # Cold boot: bring the server up on its own first so tmux-continuum
            # can auto-restore. Going straight to `new-session -s term` races
            # the restore and strands us in a fresh session instead.
            if not command tmux has-session 2>/dev/null
              command tmux start-server

              # Keep in sync with @resurrect-dir in home/tmux.nix
              if test -e $HOME/.local/share/tmux/resurrect/last
                for i in (seq 40)
                  command tmux has-session 2>/dev/null; and break
                  command sleep 0.25
                end
              end
            end

            # Land in `term` rather than whichever session was used last.
            exec tmux new-session -A -s term
          end
        end
      end
    '';
  };

  xdg.configFile."fish/functions/__nu_complete_menu.fish".source = ./fish/__nu_complete_menu.fish;
}
