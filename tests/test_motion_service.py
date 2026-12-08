import asyncio
import json
import unittest
from unittest.mock import patch

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed

from motion_service import __main__ as motion


def check_body_service():
    instances = []

    class FakeRuntime:
        def __init__(self, index):
            self.index = index
            self.latest = {'phase': 'starting', 'message': 'test runtime'}
            self.preview = None
            self.want_preview = True
            self.stopped = False
            instances.append(self)

        def start(self):
            pass

        def stop(self):
            self.stopped = True
            return True


    async def scenario():
        server = motion.PoseServer()
        async with serve(server.handler, '127.0.0.1', 0) as listener:
            port = listener.sockets[0].getsockname()[1]
            async with connect(f'ws://127.0.0.1:{port}') as client:
                assert not instances  # Connecting alone never opens a camera.
                await client.send(json.dumps({'action':'start', 'camera_index':-1}))
                assert json.loads(await client.recv())['phase'] == 'error'
                assert not instances
                await client.send(json.dumps({'action':'start', 'camera_index':0}))
                assert json.loads(await client.recv())['phase'] == 'starting'
                async with connect(f'ws://127.0.0.1:{port}') as second:
                    try:
                        await second.recv()
                        assert False, 'Second controller must be rejected'
                    except ConnectionClosed as error:
                        assert error.rcvd.code == 1013
                await client.send(json.dumps({'action':'stop'}))
                assert json.loads(await client.recv())['phase'] == 'stopped'
                assert instances[0].stopped
            await asyncio.sleep(.05)
            assert server.owner is None

    with patch.object(motion, 'PoseRuntime', FakeRuntime):
        asyncio.run(scenario())


class MotionServiceTests(unittest.TestCase):
    def test_lazy_exclusive_validated_service(self):
        check_body_service()


if __name__ == '__main__':
    unittest.main()
