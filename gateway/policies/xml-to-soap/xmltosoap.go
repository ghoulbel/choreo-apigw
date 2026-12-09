package xmltosoap

import (
	"bytes"
	"context"
	"encoding/xml"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"strconv"

	policy "github.com/wso2/api-platform/sdk/core/policy/v1alpha2"
)

const soapEnvelopeOpen = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\"><soap:Body>"
const soapEnvelopeClose = "</soap:Body></soap:Envelope>"

// XMLToSOAPPolicy wraps a bare XML payload into a SOAP 1.1 envelope.
type XMLToSOAPPolicy struct {
	soapAction string
}

func GetPolicy(
	metadata policy.PolicyMetadata,
	params map[string]interface{},
) (policy.Policy, error) {
	soapAction := ""
	if raw, ok := params["soapAction"]; ok {
		if s, ok := raw.(string); ok {
			soapAction = s
		}
	}
	slog.Debug("[XML to SOAP]: GetPolicy called")
	return &XMLToSOAPPolicy{soapAction: soapAction}, nil
}

// Mode returns the processing mode for this policy
func (p *XMLToSOAPPolicy) Mode() policy.ProcessingMode {
	return policy.ProcessingMode{
		RequestHeaderMode:  policy.HeaderModeSkip,
		RequestBodyMode:    policy.BodyModeBuffer,
		ResponseHeaderMode: policy.HeaderModeSkip,
		ResponseBodyMode:   policy.BodyModeSkip,
	}
}

// OnRequestBody wraps the request body in a SOAP 1.1 envelope.
func (p *XMLToSOAPPolicy) OnRequestBody(_ context.Context, ctx *policy.RequestContext, _ map[string]interface{}) policy.RequestAction {
	if ctx.Body == nil || !ctx.Body.Present || len(ctx.Body.Content) == 0 {
		slog.Info("[XML to SOAP]: No request body present, skipping")
		return policy.UpstreamRequestModifications{}
	}

	// Well-formedness check with a strict decoder (no CharsetReader: XXE-safe).
	decoder := xml.NewDecoder(bytes.NewReader(ctx.Body.Content))
	for {
		_, err := decoder.Token()
		if err == io.EOF {
			break
		}
		if err != nil {
			return p.badRequest("XML to SOAP: payload is not well-formed XML", err)
		}
	}

	inner := bytes.TrimSpace(ctx.Body.Content)
	// Strip a leading <?xml ...?> declaration; the root element keeps its own namespaces.
	if bytes.HasPrefix(inner, []byte("<?xml")) {
		idx := bytes.Index(inner, []byte("?>"))
		if idx >= 0 {
			inner = bytes.TrimSpace(inner[idx+2:])
		}
	}

	out := []byte(soapEnvelopeOpen + string(inner) + soapEnvelopeClose)

	headers := map[string]string{
		"content-type":   "text/xml; charset=utf-8",
		"content-length": strconv.Itoa(len(out)),
	}
	if p.soapAction != "" {
		headers["soapaction"] = p.soapAction
	}

	slog.Info("[XML to SOAP]: Wrapped request body in SOAP envelope", "bodySize", len(out))

	return policy.UpstreamRequestModifications{
		Body:         out,
		HeadersToSet: headers,
	}
}

func (p *XMLToSOAPPolicy) badRequest(message string, cause error) policy.RequestAction {
	errorResponse := map[string]interface{}{
		"error":   "Bad Request",
		"message": message,
	}
	bodyBytes, _ := json.Marshal(errorResponse)

	return policy.ImmediateResponse{
		StatusCode: 400,
		Headers: map[string]string{
			"content-type":   "application/json",
			"content-length": fmt.Sprintf("%d", len(bodyBytes)),
		},
		Body:    bodyBytes,
		IsFault: true,
		Fault: &policy.FaultDetails{
			Code:        policy.FaultCodeMediationFailed,
			Type:        policy.FaultTypeValidation,
			Direction:   policy.DirectionRequest,
			Message:     message,
			Description: cause.Error(),
		},
	}
}
