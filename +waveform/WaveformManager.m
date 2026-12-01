classdef WaveformManager < handle
%WAVEFORMMANAGER Holds the designed waveform modes and picks one for each dwell.
%   wfm = waveform.WaveformManager(p, hw)
%   wf = wfm.forDwell('search')      mode assigned to a dwell type (p.waveform.assign)
%   wf = wfm.nextForDwell('search')  the same, cycling through the PRFs of a staggered mode
%   wf = wfm.get('track')            mode (or PRF variant) by name
%   f0 = wfm.nextChannel()           carrier offset for the next dwell (frequency agility)
%   wfm.summary()                    table of mode properties
%
%   Modes are designed once up front (matched filters, sidelobe levels), as a real radar
%   would load them into its exciter and processor. A mode with several PRFs becomes one
%   designed waveform per PRF, named mode, mode_prf2, mode_prf3...; the scheduler takes them
%   in turn (staggered PRF).

    properties (SetAccess = private)
        hw              % hardware (config.derive)
        assign          % dwell type -> mode name
        agile_channels  % number of carrier channels to hop over
        agile_step      % channel spacing (Hz)
    end
    properties (Access = private)
        wfs             % struct of designed waveforms, one field per mode / PRF variant
        variants        % mode name -> cell array of its PRF variant names
        turn            % mode name -> index of the variant to use next
        rs              % the radar's own random stream (agility hops), separate from the scene's
    end

    methods
        function obj = WaveformManager(p, hw)
            obj.hw = hw;
            obj.assign = p.waveform.assign;
            obj.agile_channels = p.eccm.agile_channels;
            obj.agile_step = p.eccm.agile_step;
            seed = p.sim.seed;
            if isempty(seed)
                seed = 'shuffle';
            end
            obj.rs = RandStream('mt19937ar', 'Seed', seed);
            obj.wfs = struct();
            obj.variants = struct();
            obj.turn = struct();
            for name = fieldnames(p.waveform.modes)'
                m = p.waveform.modes.(name{1});
                prfs = m.PRF;
                names = cell(1, numel(prfs));
                for i = 1:numel(prfs)
                    names{i} = name{1};
                    if i > 1
                        names{i} = sprintf('%s_prf%d', name{1}, i);
                    end
                    m.PRF = prfs(i);
                    obj.wfs.(names{i}) = waveform.design(m, hw, names{i});
                end
                obj.variants.(name{1}) = names;
                obj.turn.(name{1}) = 1;
            end
        end

        function wf = get(obj, name)
            if ~isfield(obj.wfs, name)
                error('waveform:unknownMode', 'No waveform mode ''%s''.', name);
            end
            wf = obj.wfs.(name);
        end

        function wf = forDwell(obj, dwell_type)
            % the waveform a dwell type uses (its first PRF for a staggered mode)
            if ~isfield(obj.assign, dwell_type)
                error('waveform:unknownDwell', 'No waveform assigned to ''%s'' dwells.', dwell_type);
            end
            wf = obj.get(obj.assign.(dwell_type));
        end

        function wf = nextForDwell(obj, dwell_type)
            % waveform for the next dwell of this type: staggered modes take their PRFs in turn
            wf = obj.forDwell(dwell_type);
            mode = obj.assign.(dwell_type);
            v = obj.variants.(mode);
            if numel(v) > 1
                k = obj.turn.(mode);
                wf = obj.get(v{k});
                obj.turn.(mode) = mod(k, numel(v)) + 1;
            end
        end

        function names = modeNames(obj)
            names = fieldnames(obj.wfs)';
        end

        function r = minRangeRes(obj)
            % finest range resolution over all modes (m)
            r = min(cellfun(@(n) obj.wfs.(n).range_res, obj.modeNames()));
        end

        function R = maxRange(obj)
            % longest unambiguous range over all modes (m)
            R = max(cellfun(@(n) obj.wfs.(n).R_max, obj.modeNames()));
        end

        function f0 = nextChannel(obj)
            % random hop over the agile channels, centered on the nominal carrier
            f0 = 0;
            if obj.agile_channels > 1
                f0 = (randi(obj.rs, obj.agile_channels) - (obj.agile_channels+1)/2) * obj.agile_step;
            end
        end

        function T = summary(obj)
            names = obj.modeNames();
            n = numel(names);
            [type, used_by] = deal(cell(n, 1));
            [tau_us, B_MHz, PRF_kHz, pulses, res_m, Rmax_km, Rwin_km, vamb, vres, psl_dB, dwell_ms] = deal(zeros(n, 1));
            for k = 1:n
                wf = obj.wfs.(names{k});
                type{k} = wf.type;
                tau_us(k) = wf.tau*1e6;
                B_MHz(k) = wf.B/1e6;
                PRF_kHz(k) = wf.PRF/1e3;
                pulses(k) = wf.M;
                res_m(k) = wf.range_res;
                Rmax_km(k) = wf.R_amb/1e3;
                Rwin_km(k) = wf.R_max/1e3;
                vamb(k) = wf.v_unamb;
                vres(k) = wf.v_res;
                psl_dB(k) = util.db(wf.psl);
                dwell_ms(k) = wf.duration*1e3;
                users = fieldnames(obj.assign);
                base = regexprep(names{k}, '_prf\d+$', '');
                used_by{k} = strjoin(users(strcmp(struct2cell(obj.assign), base)), ', ');
                if isempty(used_by{k})
                    used_by{k} = '-';
                end
            end
            T = table(type, tau_us, B_MHz, PRF_kHz, pulses, res_m, Rmax_km, Rwin_km, vamb, vres, psl_dB, ...
                dwell_ms, used_by, 'RowNames', names, 'VariableNames', {'Type', 'Pulse_us', 'B_MHz', ...
                'PRF_kHz', 'Pulses', 'RangeRes_m', 'Rmax_km', 'Rwin_km', 'Vamb_mps', 'Vres_mps', 'PSL_dB', ...
                'Dwell_ms', 'UsedBy'});
        end
    end
end
