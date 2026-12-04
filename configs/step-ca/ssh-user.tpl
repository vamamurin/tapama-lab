{{- /* Nhom Authelia -> principal. Chi nhan cac nhom liet ke duoi day. */ -}}
{{- $u := .Token.preferred_username -}}
{{- $g := .Token.groups -}}
{{- if kindIs "string" $g -}}{{- $g = splitList " " $g -}}{{- end -}}
{{- $p := list -}}
{{- range $g -}}
  {{- if eq (toString .) "ssh-infra" -}}
    {{- $p = append $p "infra" -}}
    {{- $p = append $p (printf "infra:%s" $u) -}}
  {{- end -}}
  {{- if eq (toString .) "ssh-tenant" -}}
    {{- $p = append $p "tenant" -}}
    {{- $p = append $p (printf "tenant:%s" $u) -}}
  {{- end -}}
{{- end -}}
{{- if or (not $u) (not $p) -}}
  {{- fail "Token khong co preferred_username hoac khong thuoc nhom SSH nao" -}}
{{- end -}}
{
  "type": {{ toJson .Type }},
  "keyId": {{ toJson .KeyID }},
  "principals": {{ toJson ($p | uniq) }},
  "extensions": {
    "permit-pty": "",
    "permit-port-forwarding": ""
  },
  "criticalOptions": {
    "source-address": "127.0.0.1/32,10.0.10.20/32"
  }
}
