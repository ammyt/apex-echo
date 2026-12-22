import json,unittest
from unittest.mock import Mock
import run

class Runner(unittest.TestCase):
    def test_deploy(self):
        import zipfile
        sf=Mock()
        sf.target=['--target-org','personal']
        def deploy(*args):
            with zipfile.ZipFile(args[args.index('--metadata-dir')+1]) as z:
                self.assertEqual(set(z.namelist()),{'package.xml','classes/EchoValidationBenchmark.cls','classes/EchoValidationBenchmark.cls-meta.xml'})
                self.assertIn(b'<members>EchoValidationBenchmark</members>',z.read('package.xml'))
                self.assertEqual(z.read('classes/EchoValidationBenchmark.cls').count(b'@IsTest'),43)
            return {'status':'Succeeded'}
        sf.cli.side_effect=deploy
        run.ensure_installed(sf,True,False)
        sf.cli.side_effect=None
        sf.cli.return_value={'status':'Failed'}
        with self.assertRaises(RuntimeError):run.ensure_installed(sf,True,False)
        sf.query.return_value=[]
        with self.assertRaises(RuntimeError):run.ensure_installed(sf,False,False)
        sf.logging_scope.assert_not_called()
    def test_partial_log(self):
        item=dict(key='native_parents_off',cpu=27,elapsed=80,queries=1,dml=1)
        log='MAXIMUM DEBUG LOG SIZE\n|ECHO362 {"key":\n|ECHO362 '+json.dumps(item)
        self.assertEqual({item['key']:item},run.parse(log))
        self.assertEqual({},run.parse(log.splitlines()[1]))
        sf=Mock()
        sf.submit.return_value='job'
        sf.wait_for.return_value={item['key']:dict(Outcome='Pass',ApexLogId='log')}
        sf.fetch.return_value=run.parse(log),''
        row=run.collect(sf,item['key'])
        self.assertEqual(27,run.summary([row])[item['key']]['cpu'])
        sf.fetch.return_value={},'truncated'
        with self.assertRaisesRegex(RuntimeError,'truncated'):run.collect(sf,item['key'])
    def test_mismatch_and_failure(self):
        sf=Mock()
        sf.submit.return_value='job'
        sf.wait_for.return_value={'a':dict(Outcome='Fail',Message='failed')}
        with self.assertRaisesRegex(RuntimeError,'failed'):run.collect(sf,'a')
        sf.wait_for.return_value={'a':dict(Outcome='Pass',ApexLogId='log')}
        sf.fetch.return_value={'b':{}},''
        with self.assertRaisesRegex(RuntimeError,'missing marker'):run.collect(sf,'a')
if __name__=='__main__':unittest.main()
