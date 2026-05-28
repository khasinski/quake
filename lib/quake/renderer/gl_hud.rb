# frozen_string_literal: true

require "opengl"

module Quake
  module Renderer
    # Renders Quake's status bar HUD using graphics from gfx.wad.
    # Uses orthographic projection for 2D rendering on top of the 3D scene.
    #
    # Layout matches original Quake sbar.c (320x200 virtual resolution):
    #   Bottom bar (sbar): [armor_icon][armor] [face] [health] [ammo_icon][ammo]
    #   Above that (ibar): weapon slots and ammo counts
    class GLHud
      VIRTUAL_WIDTH  = 320
      VIRTUAL_HEIGHT = 200
      SBAR_HEIGHT    = 24  # status bar height
      DIGIT_WIDTH    = 24  # big number digit width
      CHAR_SIZE      = 8
      WEAPON_ICONS = [
        [:shotgun, "shotgun"],
        [:super_shotgun, "sshotgun"],
        [:nailgun, "nailgun"],
        [:super_nailgun, "snailgun"],
        [:grenade_launcher, "rlaunch"],
        [:rocket_launcher, "srlaunch"],
        [:lightning_gun, "lightng"]
      ].freeze
      INVENTORY_ITEMS = [
        [:key, :silver, "sb_key1"],
        [:key, :gold, "sb_key2"],
        [:powerup, :ring, "sb_invis"],
        [:powerup, :pentagram, "sb_invuln"],
        [:powerup, :biosuit, "sb_suit"],
        [:powerup, :quad, "sb_quad"]
      ].freeze
      INVENTORY_AMMO_TYPES = %i[shells nails rockets cells].freeze

      def initialize(wad, palette, screen_width, screen_height)
        @wad = wad
        @palette = palette
        @screen_width = screen_width
        @screen_height = screen_height
        @textures = {} # name -> { id:, width:, height: }

        upload_hud_graphics
      end

      def render(player_state, time: 0.0)
        setup_ortho

        GL.Enable(GL::TEXTURE_2D)
        GL.Enable(GL::BLEND)
        GL.BlendFunc(GL::SRC_ALPHA, GL::ONE_MINUS_SRC_ALPHA)
        GL.Disable(GL::DEPTH_TEST)
        GL.Color4f(1.0, 1.0, 1.0, 1.0)

        draw_sbar(player_state, time: time)

        GL.Enable(GL::DEPTH_TEST)
        GL.Disable(GL::BLEND)

        restore_projection
      end

      private

      def setup_ortho
        GL.MatrixMode(GL::PROJECTION)
        GL.PushMatrix
        GL.LoadIdentity
        # Y=0 at bottom, Y=200 at top (standard GL orientation)
        GL.Ortho(0, VIRTUAL_WIDTH, 0, VIRTUAL_HEIGHT, -1, 1)

        GL.MatrixMode(GL::MODELVIEW)
        GL.PushMatrix
        GL.LoadIdentity
      end

      def restore_projection
        GL.MatrixMode(GL::MODELVIEW)
        GL.PopMatrix
        GL.MatrixMode(GL::PROJECTION)
        GL.PopMatrix
        GL.MatrixMode(GL::MODELVIEW)
      end

      # Draw a QPic texture at position (x, y) where y is measured from
      # the bottom of the screen (0 = bottom edge).
      def draw_pic(x, y, name)
        tex = @textures[name]
        return unless tex

        GL.BindTexture(GL::TEXTURE_2D, tex[:id])

        w = tex[:width]
        h = tex[:height]

        GL.Begin(GL::QUADS)
        GL.TexCoord2f(0.0, 0.0); GL.Vertex2f(x, y + h)
        GL.TexCoord2f(1.0, 0.0); GL.Vertex2f(x + w, y + h)
        GL.TexCoord2f(1.0, 1.0); GL.Vertex2f(x + w, y)
        GL.TexCoord2f(0.0, 1.0); GL.Vertex2f(x, y)
        GL.End
      end

      def draw_sbar(ps, time: 0.0)
        draw_inventory(ps, time: time)

        # Sbar sits at the very bottom of the screen
        sbar_y = 0

        if ps.health <= 0
          draw_pic(0, sbar_y, "scorebar")
          return
        end

        # Status bar background (320x24)
        draw_pic(0, sbar_y, "sbar")

        draw_armor(ps, sbar_y, time: time)

        # Face (x=112)
        draw_pic(112, sbar_y, health_face(ps, time: time))

        # Health (x=136, 3 digits)
        draw_num(136, sbar_y, ps.health, 3, ps.health <= 25)

        # Ammo icon (x=224)
        ammo_icon = ammo_type_icon(ps.current_ammo_type)
        draw_pic(224, sbar_y, ammo_icon) if ammo_icon && @textures[ammo_icon]

        # Ammo count (x=248, 3 digits)
        ammo = ps.current_ammo_count
        draw_num(248, sbar_y, ammo, 3, ammo && ammo <= 10) if ammo
      end

      def draw_inventory(ps, time: 0.0)
        draw_pic(0, SBAR_HEIGHT, "ibar")

        WEAPON_ICONS.each_with_index do |(weapon, icon), index|
          next unless ps.weapons_owned.include?(weapon)

          variant = weapon_flash_variant(ps, weapon, index, time)
          draw_pic(index * 24, SBAR_HEIGHT, "#{variant}_#{icon}")
        end

        draw_inventory_ammo(ps)
        draw_inventory_items(ps, time: time)
        draw_sigils(ps)
      end

      def draw_armor(ps, y, time: 0.0)
        if powerup_item_active?(ps, :pentagram, time)
          draw_num(24, y, 666, 3, true)
          draw_pic(0, y, "disc")
          return
        end

        draw_num(24, y, ps.armor, 3, ps.armor <= 25)
        return unless ps.armor > 0

        armor_icon = case ps.armor_type
                     when 1 then "sb_armor1"
                     when 2 then "sb_armor2"
                     else "sb_armor3"
                     end
        draw_pic(0, y, armor_icon) if @textures[armor_icon]
      end

      def weapon_flash_variant(ps, weapon, index, time)
        gettime = ps.weapon_gettime[index].to_f
        flashon = ((time.to_f - gettime) * 10.0).to_i
        if gettime.positive? && flashon < 10
          return "inva#{(flashon % 5) + 1}"
        end

        ps.current_weapon == weapon ? "inv2" : "inv"
      end

      def draw_inventory_ammo(ps)
        INVENTORY_AMMO_TYPES.each_with_index do |ammo_type, index|
          num = format("%3i", ps.ammo.fetch(ammo_type, 0))
          3.times do |digit_index|
            ch = num[digit_index]
            next if ch == " "

            x = ((6 * index) + digit_index + 1) * CHAR_SIZE - 2
            draw_character(x, SBAR_HEIGHT + 16, 18 + ch.ord - "0".ord)
          end
        end
      end

      def draw_inventory_items(ps, time: 0.0)
        INVENTORY_ITEMS.each_with_index do |(type, item, icon), index|
          next unless inventory_item_active?(ps, type, item, time)

          draw_pic(192 + (index * 16), SBAR_HEIGHT, icon)
        end
      end

      def inventory_item_active?(ps, type, item, time)
        case type
        when :key
          ps.keys_owned.include?(item)
        when :powerup
          powerup_item_active?(ps, item, time)
        else
          false
        end
      end

      def draw_sigils(ps)
        4.times do |index|
          next if (ps.serverflags & (1 << index)).zero?

          draw_pic(288 + (index * 8), SBAR_HEIGHT, "sb_sigil#{index + 1}")
        end
      end

      def draw_character(x, y, num)
        return if num == 32

        tex = @textures["conchars"]
        return unless tex

        num &= 255
        row = num >> 4
        col = num & 15
        step = 1.0 / 16.0
        s = col * step
        t = row * step

        GL.BindTexture(GL::TEXTURE_2D, tex[:id])
        GL.Begin(GL::QUADS)
        GL.TexCoord2f(s, t); GL.Vertex2f(x, y + CHAR_SIZE)
        GL.TexCoord2f(s + step, t); GL.Vertex2f(x + CHAR_SIZE, y + CHAR_SIZE)
        GL.TexCoord2f(s + step, t + step); GL.Vertex2f(x + CHAR_SIZE, y)
        GL.TexCoord2f(s, t + step); GL.Vertex2f(x, y)
        GL.End
      end

      # Draw a right-justified number using big digit graphics.
      # x is the LEFT edge of the digit field.
      # Matches Quake's Sbar_DrawNum exactly.
      def draw_num(x, y, value, digits, red = false)
        return unless value

        value = value.to_i
        negative = value < 0
        value = value.abs

        str = value.to_s
        str = "-#{str}" if negative

        # Right-justify: pad left with empty space
        if str.length < digits
          x += (digits - str.length) * DIGIT_WIDTH
        end

        # Truncate from left if too many digits
        ptr = str.length > digits ? str[str.length - digits..] : str

        ptr.each_char do |ch|
          prefix = red ? "anum_" : "num_"
          if ch == "-"
            draw_pic(x, y, "#{prefix}minus")
          else
            draw_pic(x, y, "#{prefix}#{ch}")
          end
          x += DIGIT_WIDTH
        end
      end

      def health_face(player_state, time: 0.0)
        if powerup_item_active?(player_state, :ring, time) &&
           powerup_item_active?(player_state, :pentagram, time)
          return "face_inv2"
        end
        return "face_quad" if powerup_item_active?(player_state, :quad, time)
        return "face_invis" if powerup_item_active?(player_state, :ring, time)
        return "face_invul2" if powerup_item_active?(player_state, :pentagram, time)

        health = player_state.health
        # Quake face mapping: face1 = best (health 100+), face5 = worst (near death)
        # sb_faces[4] = face1, sb_faces[0] = face5
        # f = health >= 100 ? 4 : health / 20
        f = health >= 100 ? 4 : [health / 20, 0].max
        prefix = time.to_f <= player_state.face_anim_time.to_f ? "face_p" : "face"
        "#{prefix}#{5 - f}"
      end

      def powerup_item_active?(player_state, powerup, time)
        player_state.powerup_item_active?(powerup, game_time: time)
      end

      def ammo_type_icon(ammo_type)
        case ammo_type
        when :shells  then "sb_shells"
        when :nails   then "sb_nails"
        when :rockets then "sb_rocket"
        when :cells   then "sb_cells"
        end
      end

      def upload_hud_graphics
        upload_charset

        # Status bar background
        upload_wad_pic("sbar")
        upload_wad_pic("ibar")
        upload_wad_pic("scorebar")

        # Big numbers (0-9) and alternate (red) numbers
        10.times do |i|
          upload_wad_pic("num_#{i}")
          upload_wad_pic("anum_#{i}")
        end
        upload_wad_pic("num_minus")
        upload_wad_pic("anum_minus")
        upload_wad_pic("num_colon")
        upload_wad_pic("num_slash")

        # Face graphics
        (1..5).each { |i| upload_wad_pic("face#{i}") }
        (1..5).each { |i| upload_wad_pic("face_p#{i}") }
        upload_wad_pic("face_invis")
        upload_wad_pic("face_invul2")
        upload_wad_pic("face_inv2")
        upload_wad_pic("face_quad")

        # Armor icons
        upload_wad_pic("disc")
        upload_wad_pic("sb_armor1")
        upload_wad_pic("sb_armor2")
        upload_wad_pic("sb_armor3")

        # Ammo type icons
        upload_wad_pic("sb_shells")
        upload_wad_pic("sb_nails")
        upload_wad_pic("sb_rocket")
        upload_wad_pic("sb_cells")

        WEAPON_ICONS.each do |_weapon, icon|
          upload_wad_pic("inv_#{icon}")
          upload_wad_pic("inv2_#{icon}")
          (1..5).each { |i| upload_wad_pic("inva#{i}_#{icon}") }
        end

        INVENTORY_ITEMS.each { |_type, _item, icon| upload_wad_pic(icon) }
        (1..4).each { |i| upload_wad_pic("sb_sigil#{i}") }

        count = @textures.size
        puts "Loaded #{count} HUD graphics from WAD"
      end

      def upload_wad_pic(name)
        qpic = @wad.read_qpic(name)
        return unless qpic

        rgba = @palette.indexed_to_rgba(qpic.pixels, transparent_index: 255)

        buf = "\0" * 4
        GL.GenTextures(1, buf)
        tex_id = buf.unpack1("V")

        GL.BindTexture(GL::TEXTURE_2D, tex_id)
        GL.TexImage2D(GL::TEXTURE_2D, 0, GL::RGBA,
                      qpic.width, qpic.height, 0,
                      GL::RGBA, GL::UNSIGNED_BYTE, rgba)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MIN_FILTER, GL::NEAREST)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MAG_FILTER, GL::NEAREST)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_S, GL::CLAMP_TO_EDGE)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_T, GL::CLAMP_TO_EDGE)

        @textures[name] = { id: tex_id, width: qpic.width, height: qpic.height }
      end

      def upload_charset
        return unless @wad.list.include?("conchars")

        pixels = @wad.read("conchars").dup
        pixels = pixels.bytes.map { |idx| idx.zero? ? 255 : idx }.pack("C*")
        rgba = @palette.indexed_to_rgba(pixels, transparent_index: 255)

        buf = "\0" * 4
        GL.GenTextures(1, buf)
        tex_id = buf.unpack1("V")

        GL.BindTexture(GL::TEXTURE_2D, tex_id)
        GL.TexImage2D(GL::TEXTURE_2D, 0, GL::RGBA,
                      128, 128, 0,
                      GL::RGBA, GL::UNSIGNED_BYTE, rgba)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MIN_FILTER, GL::NEAREST)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MAG_FILTER, GL::NEAREST)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_S, GL::CLAMP_TO_EDGE)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_T, GL::CLAMP_TO_EDGE)

        @textures["conchars"] = { id: tex_id, width: 128, height: 128 }
      end
    end
  end
end
