"""Streamlit chat UI — Front Door #1 to the agent.

Flow: user logs in with Cognito → we get their access token → we invoke the
AgentCore Runtime agent, forwarding that token so the runtime knows *which user*
is asking (this is what carries identity through for per-user tooling). The agent
connects to the Gateway and uses whatever tools are attached.

Env (set by the streamlit-service Terraform module):
  AWS_REGION, RUNTIME_ARN, COGNITO_CLIENT_ID
"""

import json
import os
import re

import boto3
import plotly.graph_objects as go
import streamlit as st

REGION = os.environ["AWS_REGION"]
RUNTIME_ARN = os.environ["RUNTIME_ARN"]
CLIENT_ID = os.environ["COGNITO_CLIENT_ID"]

st.set_page_config(page_title="AgentCore Demo", page_icon="🤖")


def login(username: str, password: str) -> dict:
    cog = boto3.client("cognito-idp", region_name=REGION)
    res = cog.initiate_auth(
        ClientId=CLIENT_ID,
        AuthFlow="USER_PASSWORD_AUTH",
        AuthParameters={"USERNAME": username, "PASSWORD": password},
    )
    return res["AuthenticationResult"]


def _parse_response(resp) -> str:
    body = resp.get("response")
    if body is None:
        return json.dumps(resp)[:4000]
    raw = body.read() if hasattr(body, "read") else body
    if isinstance(raw, (bytes, bytearray)):
        raw = raw.decode("utf-8", "ignore")
    try:
        data = json.loads(raw)
        return data.get("result", raw) if isinstance(data, dict) else raw
    except json.JSONDecodeError:
        return raw


def invoke_agent(prompt: str, access_token: str, user_id: str) -> str:
    client = boto3.client("bedrock-agentcore", region_name=REGION)

    # Forward the signed-in user's token to the runtime (carries user identity).
    def _inject_bearer(request, **kwargs):
        request.headers["Authorization"] = f"Bearer {access_token}"

    client.meta.events.register("before-send.bedrock-agentcore.InvokeAgentRuntime", _inject_bearer)
    resp = client.invoke_agent_runtime(
        agentRuntimeArn=RUNTIME_ARN,
        qualifier="DEFAULT",
        runtimeUserId=user_id,
        payload=json.dumps({"prompt": prompt}),
    )
    return _parse_response(resp)


# --- chart rendering -------------------------------------------------------
def _infer_label_value(rows: list) -> tuple[list, list]:
    """From [{str_field, num_field, ...}, ...] infer which key is label vs value."""
    if not rows or not isinstance(rows[0], dict):
        return [], []
    first = rows[0]
    label_key = next((k for k, v in first.items() if isinstance(v, str)), None)
    value_key = next((k for k, v in first.items() if isinstance(v, (int, float))), None)
    if not label_key or not value_key:
        return [], []
    return (
        [str(r.get(label_key, "")) for r in rows],
        [float(r.get(value_key, 0)) for r in rows],
    )


def _normalise_chart(obj: dict) -> dict | None:
    """Turn any chart-shaped JSON into {type, title, labels, values}."""
    # Format A — our prescribed format: {"chart": {"type":"bar","data":[{"label":"X","value":Y}]}}
    if "chart" in obj and isinstance(obj["chart"], dict):
        c = obj["chart"]
        data = c.get("data", [])
        labels = [str(d.get("label", d.get("name", d.get("product", "")))) for d in data]
        values = [float(d.get("value", d.get("total_sales", d.get("amount", 0)))) for d in data]
        return {"type": c.get("type", "bar"), "title": c.get("title", ""), "labels": labels, "values": values}

    # Format B — Nova Pro style: {"bar_chart":[...]} / {"pie_chart":[...]} / {"line_chart":[...]}
    for key in ("bar_chart", "pie_chart", "line_chart"):
        if key in obj and isinstance(obj[key], list):
            labels, values = _infer_label_value(obj[key])
            if labels and values:
                return {"type": key.replace("_chart", ""), "title": "", "labels": labels, "values": values}

    # Format C — generic {"data":[...]} with optional "type" and "title"
    if "data" in obj and isinstance(obj["data"], list):
        labels, values = _infer_label_value(obj["data"])
        if labels and values:
            return {"type": obj.get("type", "bar"), "title": obj.get("title", ""), "labels": labels, "values": values}

    # Format D — top-level array of objects e.g. [{"product":"X","total_sales":Y}]
    return None


def _extract_chart(text: str) -> dict | None:
    """Find any JSON block in text and try to normalise it into a chart."""
    candidates = []
    # Code-fenced blocks first
    for block in re.findall(r"```(?:json)?\s*(\{.*?\}|\[.*?\])\s*```", text, re.DOTALL):
        try:
            candidates.append(json.loads(block))
        except json.JSONDecodeError:
            pass
    # Bare JSON objects (scan for opening braces)
    for match in re.finditer(r"\{", text):
        try:
            obj = json.loads(text[match.start():])
            if isinstance(obj, dict):
                candidates.append(obj)
                break
        except json.JSONDecodeError:
            pass
    for obj in candidates:
        if isinstance(obj, dict):
            chart = _normalise_chart(obj)
            if chart:
                return chart
    return None


def _render_chart(chart: dict) -> None:
    chart_type = chart["type"].lower()
    labels, values = chart["labels"], chart["values"]
    title = chart.get("title", "")

    if chart_type == "pie":
        fig = go.Figure(go.Pie(labels=labels, values=values, hole=0.3))
    elif chart_type == "line":
        fig = go.Figure(go.Scatter(x=labels, y=values, mode="lines+markers"))
    else:
        fig = go.Figure(go.Bar(x=labels, y=values))

    fig.update_layout(title_text=title, margin=dict(t=40, b=20))
    st.plotly_chart(fig, use_container_width=True)


def _display_answer(answer: str) -> None:
    chart = _extract_chart(answer)
    if chart:
        clean = re.sub(r"```(?:json)?\s*[\{\[].*?[\}\]]\s*```", "", answer, flags=re.DOTALL).strip()
        # Also strip bare JSON objects from the end of the text
        clean = re.sub(r"\s*\{[\s\S]*\}\s*$", "", clean).strip()
        if clean:
            st.write(clean)
        _render_chart(chart)
    else:
        st.write(answer)


# --- UI --------------------------------------------------------------------
if "auth" not in st.session_state:
    st.session_state.auth = None

if st.session_state.auth is None:
    st.title("🤖 AgentCore Demo — sign in")
    with st.form("login"):
        username = st.text_input("Username")
        password = st.text_input("Password", type="password")
        if st.form_submit_button("Sign in"):
            try:
                st.session_state.auth = login(username, password)
                st.session_state.user_id = username
                st.rerun()
            except Exception as e:
                st.error(f"Login failed: {e}")
    st.stop()

st.title("🤖 AgentCore Demo")
st.caption("Ask across every tool on the Gateway: the shop DB.")

if "messages" not in st.session_state:
    st.session_state.messages = []
for m in st.session_state.messages:
    st.chat_message(m["role"]).write(m["content"])

if prompt := st.chat_input("Ask the agent..."):
    st.session_state.messages.append({"role": "user", "content": prompt})
    st.chat_message("user").write(prompt)
    with st.chat_message("assistant"):
        with st.spinner("Thinking..."):
            try:
                answer = invoke_agent(
                    prompt,
                    st.session_state.auth["AccessToken"],
                    st.session_state.user_id,
                )
            except Exception as e:
                answer = f"Error: {e}"
            _display_answer(answer)
    st.session_state.messages.append({"role": "assistant", "content": answer})
