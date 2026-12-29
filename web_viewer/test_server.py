"""Offline protocol checks; no real COM port or camera is opened."""
import json,threading,time,unittest
from urllib.request import Request,urlopen
from urllib.error import HTTPError
from unittest.mock import patch
import server

class TelemetryTests(unittest.TestCase):
    def test_perf_and_expiration(self):
        t=server.Telemetry()
        self.assertFalse(t.state()['perf_fresh'])
        t.add('PERF mode=optimized fps_milli=7654 wait_us=3 compose_us=4 pre_us=5 infer_us=6 decode_us=7 total_us=8 frames=15')
        self.assertEqual(t.state()['perf']['fps_milli'],7654)
        self.assertTrue(t.state()['perf_fresh'])
        t.perf_at=time.monotonic()-8
        self.assertFalse(t.state()['perf_fresh'])
        t.disconnect();self.assertIsNone(t.state()['perf'])
    def test_face_sources_and_none(self):
        t=server.Telemetry()
        t.add('FACE0[f1]: (1,2)-(3,4) score=990/1000 distance=1.2m source=stereo')
        t.add('FACE1[f1]: (1,2)-(3,4) score=990/1000 distance=1.3m')
        t.add('source=fallback')
        self.assertEqual([f['source'] for f in t.state()['faces']],['stereo','fallback'])
        t.add('FACE[f2]: none');self.assertEqual(t.state()['faces'],[])
    def test_malformed_and_bounded_logs(self):
        t=server.Telemetry();t.add('PERF fps_milli=not_a_number')
        self.assertIsNone(t.state()['perf'])
        for i in range(150):t.add(str(i))
        self.assertEqual(len(t.state()['logs']),100)

class HttpTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.http=server.ThreadingHTTPServer(('127.0.0.1',0),server.Handler)
        cls.url='http://127.0.0.1:'+str(cls.http.server_address[1])
        cls.thread=threading.Thread(target=cls.http.serve_forever,daemon=True);cls.thread.start()
    @classmethod
    def tearDownClass(cls):cls.http.shutdown();cls.http.server_close();cls.thread.join()
    def request(self,path,body=None,origin=None):
        headers={'Content-Type':'application/json'}
        if origin:headers['Origin']=origin
        req=Request(self.url+path,data=body,headers=headers)
        try:
            with urlopen(req,timeout=3) as r:return r.status,r.read(),r.headers
        except HTTPError as e:
            try:return e.code,e.read(),e.headers
            finally:e.close()
    def test_health_and_static(self):
        self.assertEqual(json.loads(self.request('/api/health')[1])['service'],'ax7021_stereo_viewer')
        for path in ['/','/app.js','/style.css']:
            status,body,headers=self.request(path)
            self.assertEqual(status,200);self.assertGreater(len(body),100)
            self.assertEqual(headers['X-Content-Type-Options'],'nosniff')
    def test_no_arbitrary_files(self):
        self.assertEqual(self.request('/../server.py')[0],404)
        self.assertEqual(self.request('/%2e%2e/server.py')[0],404)
    def test_origin_and_json(self):
        self.assertEqual(self.request('/api/disconnect',b'{}','https://example.com')[0],403)
        self.assertEqual(self.request('/api/connect',b'[]')[0],400)
        self.assertEqual(self.request('/api/connect',b'{')[0],400)
        with patch.object(server.telemetry,'connect',side_effect=ValueError('missing port')):
            self.assertEqual(self.request('/api/connect',b'{"port":"COM999"}')[0],400)
        self.assertEqual(self.request('/api/disconnect',b'{}',self.url)[0],200)

if __name__=='__main__':unittest.main()
