{{ if or (len .Jsr) (len .Dyn) .Cond -}}
reg jsr_en;
reg [{{ sub .Aw 1}}:0] jsr_ua, jsr_ret, uaddr;
{{- end }}

{{ if not .Fields }}{{ range .Ss }}{{ if .Values }}// wire [{{ sub .Bw 1 }}:0] {{ lower .Name }}_sel;
{{end}}{{ end }}
{{ range .Ss }}{{ if not .Values }}// wire       {{ lower .Name }};
{{end}}{{ end }}{{ else }}// fields and flags are declared below
{{ end }}
{{ if .External }}// external microcode ROM: the RTL drives ucode_data from {{.Rom}}
wire [{{ sub .Dw 1 }}:0] ucode_data;
{{ else }}reg  [{{ sub .Dw 1 }}:0] ucode_rom[0:2**{{.Aw}}-1];
{{ if .Latch }}reg  {{else}}wire {{end}}[{{ sub .Dw 1 }}:0] ucode_data;

initial begin
    $readmemb("{{.Rom}}",ucode_rom);
end

{{ if .Latch }}always @(posedge clk) if(!cen) ucode_data = ucode_rom[uaddr];{{- else -}}
               assign ucode_data = ucode_rom[uaddr];{{ end }}
{{ end }}
{{ if .Fields }}{{ .FieldDecl }}{{ else }}{{ range .Ss }}{{ if not .Values }}assign {{ lower .Name | printf "%-11s" }}= ucode_data[{{ printf "%2d" .Pos }}+:{{ .Bw }}];
{{end}}{{- end }}
{{- range .Ss }}{{ if .Values }}assign {{ lower .Name | printf "%s_sel" | printf "%-11s" }}= ucode_data[{{ printf "%2d" .Pos }}+:{{ .Bw }}];
{{end}}{{- end }}{{ end }}

{{- $aw := .Aw }}
{{- $entryLen := .EntryLen }}
{{ if .Cond }}
wire cond_ok = ucode_cond({{ .IfSig }}, ucode_conds);
{{ end }}{{ if or .Jsr .Dyn }}
always @* begin
    case( jsr_sel ){{ range .Jsr }}{{ if .Name }}
        {{ printf "%s_JSR:" .Name | printf "%-12s" | upper }} begin jsr_en={{ $.En }}; jsr_ua = {{ if $.Packed }}{{ printf "%d" $aw }}'{{ printf "h%X" .Start }}{{ else }}{{ printf "%d" $aw }}'{{ printf "h%02X*" .Start}}{{printf "%d" $aw}}'d{{ $entryLen }}{{ end }}; end {{ end -}}{{ end }}{{ range .Dyn }}
        {{ printf "%s_JSR:" .Name | printf "%-12s" | upper }} begin jsr_en={{ $.En }}; jsr_ua = {{ .Func }}({{ .Ir }}); end {{ end }}
        RET_JSR:     begin jsr_en={{ .En }}; jsr_ua = jsr_ret; end
        default:     begin jsr_en=0; jsr_ua = 'h00; end
    endcase
end
{{ end }}