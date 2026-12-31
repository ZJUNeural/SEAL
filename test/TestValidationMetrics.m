classdef TestValidationMetrics < matlab.unittest.TestCase
    methods (TestClassSetup)
        function useProjectMetrics(tc)
            root = fileparts(fileparts(mfilename('fullpath')));
            tc.addTeardown(@path, path);
            folder = fullfile(root, 'Validation', 'Metrics');
            addpath(folder, '-begin');
            for name = {'seal_evaluate_spatial_metrics', 'calculate_emd_sinkhorn'}
                tc.assertEqual(which(name{1}), fullfile(folder, [name{1} '.m']));
            end
        end
    end

    methods (Test)
        function distinguishSeedAndSupport(tc)
            info.Vertices = [(0:4).' zeros(5,2)];
            r = seal_evaluate_spatial_metrics([0 0 1 0 0], [2 3], 2, info, ...
                'MetricsToCompute', {'DLE','SeedDLE','SD'});
            tc.verifyEqual(r.MeanDLE, 0);
            tc.verifyEqual(r.DLEMissingTrueIndices, 2);
            tc.verifyEqual(r.MeanSeedDLE, 1);
            tc.verifyEqual(r.SD, 0);
        end

        function meshAndMatrixAgree(tc)
            info.Vertices = [0 0 0; 1 0 0; 1 1 0; 5 5 0];
            info.VertConn = sparse([2 3], [1 2], 1, 4, 4);
            opts = {'MetricsToCompute', {'DLE','SeedDLE','SD','EMD'}, ...
                'DistanceType','geodesic','EMDSolverPolicy','sinkhorn'};
            x = [0 0 1 0];
            r = seal_evaluate_spatial_metrics(x, 1, 1, info, opts{:});
            tc.verifyEqual(r.MeanDLE, 2);
            tc.verifyEqual(r.MeanSeedDLE, 2);
            tc.verifyEqual(r.SD, 2);
            tc.verifyEqual(r.EMD, 2, 'AbsTol', 1e-8);
            tc.verifyEqual(r.EMD_Details.CostMatrixMethod, 'geodesic_graph_shortest_path');
            info.GeodesicDistanceMatrix = [0 1 2 Inf; 1 0 1 Inf; 2 1 0 Inf; Inf Inf Inf 0];
            q = seal_evaluate_spatial_metrics(x, 1, 1, info, opts{:});
            tc.verifyEqual(q.SD, r.SD);
            tc.verifyEqual(q.MeanDLE, r.MeanDLE);
            tc.verifyEqual(q.EMD, r.EMD, 'AbsTol', 1e-8);
            tc.verifyEqual(q.EMD_Details.CostMatrixMethod, 'geodesic_distance_matrix');
        end

        function unreachablePositiveMass(tc)
            info.Vertices = [(0:2).' zeros(3,2)];
            info.VertConn = sparse(1, 2, 1, 3, 3);
            r = seal_evaluate_spatial_metrics([0 0 1], 1, 1, info, ...
                'MetricsToCompute', {'SD','EMD'}, 'DistanceType','geodesic', ...
                'EMDSolverPolicy','sinkhorn');
            tc.verifyEqual(r.SD, Inf);
            tc.verifyTrue(r.EMD_Details.IsApproximate);
            tc.verifyEqual(r.EMD_Details.DisconnectedCostPenalty, 2);
            tc.verifyEqual(r.EMD, 2, 'AbsTol', 1e-8);
        end

        function disconnectedWithoutCostScale(tc)
            info.Vertices = [0 0 0; 1 0 0];
            info.VertConn = sparse(2, 2);
            id = 'seal_evaluate_spatial_metrics:EMDFailed';
            tc.addTeardown(@warning, warning('off', id));
            r = seal_evaluate_spatial_metrics([0 1], 1, 1, info, ...
                'MetricsToCompute', {'EMD'}, 'DistanceType','geodesic');
            tc.verifyTrue(isnan(r.EMD));
            tc.verifyEqual(r.EMD_Details.ErrorIdentifier, 'SEAL:Metrics:DisconnectedTransport');
        end

        function emdSupportsBothSignatures(tc)
            args = {[1;0], [0;1], [0 1;1 0], 1, 500, 1e-5};
            legacy = calculate_emd_sinkhorn(args{:});
            [d, details] = calculate_emd_sinkhorn(args{:}, 'sinkhorn', 200);
            tc.verifyEqual(legacy, 1, 'AbsTol', 1e-8);
            tc.verifyEqual(d, 1, 'AbsTol', 1e-8);
            tc.verifyTrue(details.SinkhornConverged);
        end
    end
end
