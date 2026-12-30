# llama-swap statistics: REST sensors polling its JSON API (its Prometheus
# endpoint has no token metrics) and their dashboard.
{ config, lib, ... }:
let
  ha = config.extra.homeassistant.lib;
  inherit (ha) heading tile graph;

  # HA shares the host network, so it reaches the container directly
  url = "http://${
    config.containers."llama-swap".localAddress
  }:${toString config.extra.llm.llama-swap.port}";

  sensor =
    id: name: value_template: extra:
    {
      inherit name value_template;
      unique_id = "llama_${id}";
    }
    // extra;
  # card label: the sensor name without its "LLM " prefix
  ref = s: ha.ref (ha.entityOf s.name) (lib.toSentenceCase (lib.removePrefix "LLM " s.name));

  # under the "Last request" heading the "last" goes without saying
  lastTile =
    s: tile (ha.ref (ha.entityOf s.name) (lib.toSentenceCase (lib.removePrefix "LLM last " s.name)));

  counter = unit: {
    unit_of_measurement = unit;
    state_class = "total_increasing";
  };
  measurement = unit: {
    unit_of_measurement = unit;
    state_class = "measurement";
  };
  speed = measurement "tok/s";

  # /api/metrics/stats: totals over the whole activity database
  total =
    id: name: field:
    sensor id name "{{ value_json.${field} }}";
  # the histograms are null until a request reported a speed
  percentile =
    id: name: histogram: p:
    sensor id name "{{ value_json.${histogram}.${p} | round(1) if value_json.${histogram} else none }}"
      speed;

  totals = {
    requests = total "requests" "LLM requests" "total_requests" (counter "requests");
    input = total "input_tokens" "LLM input tokens" "total_input_tokens" (counter "tokens");
    output = total "output_tokens" "LLM output tokens" "total_output_tokens" (counter "tokens");
    cached = total "cached_tokens" "LLM cached tokens" "total_cache_tokens" (counter "tokens");
    promptP50 = percentile "prompt_speed_p50" "LLM prompt speed p50" "prompt_histogram" "p50";
    promptP95 = percentile "prompt_speed_p95" "LLM prompt speed p95" "prompt_histogram" "p95";
    genP50 = percentile "generation_speed_p50" "LLM generation speed p50" "gen_histogram" "p50";
    genP95 = percentile "generation_speed_p95" "LLM generation speed p95" "gen_histogram" "p95";
  };

  # /api/metrics/activity: the newest request. Missing values (no request
  # yet, or llama-server did not report them: -1) show as unknown.
  lastValue =
    id: name: path: format: unit:
    sensor id name
      "{% set v = value_json.data[0].${path} if value_json.data else -1 %}{{ v | ${format} if v >= 0 else none }}"
      (measurement unit);

  last = {
    model =
      sensor "last_model" "LLM last model" "{{ value_json.data[0].model if value_json.data else none }}"
        {
          icon = "mdi:robot";
        };
    promptSpeed =
      lastValue "last_prompt_speed" "LLM last prompt speed" "tokens.prompt_per_second" "round(1)"
        "tok/s";
    genSpeed =
      lastValue "last_generation_speed" "LLM last generation speed" "tokens.tokens_per_second" "round(1)"
        "tok/s";
    input = lastValue "last_input_tokens" "LLM last input tokens" "tokens.input_tokens" "int" "tokens";
    output =
      lastValue "last_output_tokens" "LLM last output tokens" "tokens.output_tokens" "int"
        "tokens";
    cached =
      lastValue "last_cached_tokens" "LLM last cached tokens" "tokens.cache_tokens" "int"
        "tokens";
    duration =
      lastValue "last_duration" "LLM last duration" "duration_ms" "multiply(0.001) | round(1)"
        "s";
  };

  loaded =
    sensor "loaded_models" "LLM loaded models"
      "{{ value_json.running | map(attribute='model') | join(', ') or 'none' }}"
      { icon = "mdi:memory"; };

  resource = path: sensors: {
    resource = "${url}${path}";
    scan_interval = 30;
    sensor = sensors;
  };

  # tokens (or requests) added per day
  perDay = title: sensors: {
    type = "statistics-graph";
    inherit title;
    days_to_show = 30;
    period = "day";
    stat_types = [ "change" ];
    chart_type = "bar";
    entities = map ref sensors;
  };

  section = title: cards: {
    type = "grid";
    cards = [ (heading title) ] ++ cards;
  };
  fullWidth = card: card // { grid_options.columns = "full"; };
in
{
  extra.homeassistant = {
    extraComponents = [ "rest" ];

    settings.rest = [
      (resource "/api/metrics/stats" (lib.attrValues totals))
      (resource "/api/metrics/activity?limit=1" (lib.attrValues last))
      (resource "/running" [ loaded ])
    ];

    dashboards.llm-stats = {
      title = "LLM";
      icon = "mdi:brain";
      views = [
        {
          path = "llm";
          title = "LLM";
          type = "sections";
          max_columns = 3;
          sections = [
            (section "Now" (
              [
                (fullWidth (tile (ref loaded)))
                (heading "Last request")
                (fullWidth (lastTile last.model))
              ]
              ++ map lastTile [
                last.promptSpeed
                last.genSpeed
                last.input
                last.output
                last.cached
                last.duration
              ]
            ))
            (section "Totals" (
              map (s: tile (ref s)) [
                totals.input
                totals.output
                totals.cached
                totals.requests
              ]
              ++ [
                (perDay "Tokens per day" [
                  totals.input
                  totals.output
                  totals.cached
                ])
                (perDay "Requests per day" [ totals.requests ])
              ]
            ))
            (section "Speed" [
              (graph "Prompt processing" (
                map ref [
                  last.promptSpeed
                  totals.promptP50
                  totals.promptP95
                ]
              ))
              (graph "Generation" (
                map ref [
                  last.genSpeed
                  totals.genP50
                  totals.genP95
                ]
              ))
            ])
          ];
        }
      ];
    };
  };
}
