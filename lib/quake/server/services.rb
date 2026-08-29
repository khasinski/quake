# frozen_string_literal: true

module Quake
  module Server
    # Everything the QuakeC server needs from the outside world -- sound,
    # particles, console output, model bounds, level changes. The base class is
    # a working no-op implementation so the server can run headless in tests;
    # Quake::Game::Engine supplies a subclass that drives the real renderer,
    # mixer and console.
    #
    # This stands in for the parts of sv_main.c that write to network buffers.
    # There is no netcode yet, so messages are delivered locally.
    class Services
      # PF_setmodel needs the model's bounding box (NQ applies it for every
      # model type, not just brush submodels). Return [mins, maxs] or nil.
      def model_bounds(_name)
        nil
      end

      def load_model(_name); end

      # PF_sound / SV_StartSound
      def start_sound(edict, channel, sample, volume, attenuation); end

      # PF_ambientsound
      def ambient_sound(origin, sample, volume, attenuation); end

      # PF_particle / SV_StartParticle
      def particle(origin, dir, color, count); end

      # PF_bprint / PF_sprint / PF_centerprint / PF_dprint.
      # kind is :broadcast, :client, :center or :developer.
      def print(kind, text, client_edict = nil); end

      # PF_stuffcmd / PF_localcmd
      def stuffcmd(client_edict, text); end
      def localcmd(text); end

      # PF_lightstyle, after the server has stored it
      def lightstyle(index, value); end

      # PF_changelevel
      def changelevel(map_name); end

      # PF_makestatic -- the edict is freed right after this returns, so the
      # snapshot hash is all the renderer will ever see of it.
      def make_static(snapshot); end

      # The Write* builtins. dest is :broadcast/:one/:all/:init, kind is one of
      # :byte :char :short :long :coord :angle :string :entity.
      def write_message(dest, kind, value, msg_entity); end
    end
  end
end
