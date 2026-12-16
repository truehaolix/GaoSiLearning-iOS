import json
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlsplit


QUESTION = "/api/wrong-questions/synthetic-perimeter"
LESSON = QUESTION + "/dynamic-explanations/synthetic-lesson"
STEM = "花坛长八米，宽三米。围一圈需要多少米？"
ANSWER = "22"
REASON = "Two long and two short sides"
PAUSED = "这道错题有一轮复测待完成，提交后可以回看分步讲解。"


class Fixture(BaseHTTPRequestHandler):
    stage = "unpublished"
    views = 0
    paused_opens = 0
    submissions = 0

    def log_message(self, format, *args):
        pass

    def reply(self, body, status=200, cookie=False):
        payload = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        if cookie:
            self.send_header("Set-Cookie", "session=synthetic-fixture; Path=/; HttpOnly")
        self.end_headers()
        self.wfile.write(payload)

    def lesson(self):
        retest = {"availableOn": "2099-01-01"} if self.stage == "delayed" else {"stem": STEM}
        if self.stage == "ready":
            return {
                "id": "synthetic-lesson",
                "title": "独立复测 · 花坛围绳",
                "canvas": {"width": 800, "height": 450},
                "frames": [{"caption": PAUSED, "shapes": []}],
                "reviewPaused": True,
                "retest": retest,
            }
        if self.stage in {"submitted", "reviewed"}:
            retest["attempt"] = {"answerText": ANSWER, "reasoning": REASON}
        if self.stage == "reviewed":
            retest["attempt"]["review"] = {"result": "能独立解释", "note": "四条边均已计入。"}
        return {
            "id": "synthetic-lesson",
            "title": "沿四条边走一圈",
            "canvas": {"width": 200, "height": 120},
            "frames": [
                {"caption": "从一个角出发。",
                 "shapes": [{"kind": "line", "x1": 20, "y1": 20, "x2": 180, "y2": 20}]},
                {"caption": "围一圈回到起点。",
                 "shapes": [{"kind": "rect", "x": 20, "y": 20, "width": 160, "height": 80}]},
            ],
            "retest": retest,
        }

    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/__fixture":
            return self.reply({
                "views": self.views, "pausedOpens": self.paused_opens, "submissions": self.submissions,
            })
        if self.headers.get("Cookie") != "session=synthetic-fixture":
            return self.reply({"error": "缺少合成会话"}, 401)
        if path == "/api/students":
            return self.reply({"students": [{"id": "fixture-student"}]})
        if path == "/api/wrong-questions":
            return self.reply({"wrongQuestions": [{
                "id": "synthetic-perimeter",
                "subject": "数学",
                "knowledgePoint": "长方形周长",
                "mistakeCause": "漏算两边",
                "questionTitle": "给彩纸围一圈彩带",
            }]})
        if path == "/api/review-schedules":
            return self.reply({"reviewSchedules": []})
        if path == QUESTION + "/perimeter-lessons":
            return self.reply({"lessons": [] if self.stage in {"unpublished", "withdrawn"} else [self.lesson()]})
        self.reply({"error": "未预期的读取"}, 404)

    def do_POST(self):
        path = urlsplit(self.path).path
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if path.startswith("/__fixture/"):
            expected = {"unpublished": "delayed", "delayed": "ready", "submitted": "reviewed", "reviewed": "withdrawn"}
            stage = path.rsplit("/", 1)[-1]
            if expected.get(self.stage) != stage:
                return self.reply({"error": "合成课堂状态与预期不符"}, 409)
            type(self).stage = stage
            return self.reply({"stage": self.stage})
        if path == "/api/login" and body == {"phone": "00031900103", "password": "fixture-only"}:
            return self.reply({"user": {"id": "fixture-account", "name": "合成学生", "role": "student"}}, cookie=True)
        if self.headers.get("Cookie") != "session=synthetic-fixture":
            return self.reply({"error": "缺少合成会话"}, 401)
        if path == LESSON + "/view" and self.stage not in {"unpublished", "withdrawn"}:
            if self.stage == "ready":
                type(self).paused_opens += 1
                return self.reply({"openedAt": None, "reviewPaused": True})
            type(self).views += 1
            return self.reply({"openedAt": "2026-12-16T00:00:00.000Z"})
        if path == LESSON + "/retest" and self.stage == "ready" and body == {"answerText": ANSWER, "reasoning": REASON}:
            type(self).submissions += 1
            type(self).stage = "submitted"
            return self.reply({"attempt": self.lesson()["retest"]["attempt"]}, 201)
        self.reply({"error": "未预期的复测提交"}, 409)


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", 48194), Fixture).serve_forever()
