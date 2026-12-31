function chanlocs = seal_parseChanlocsMat( filePath)
        rawData = load(filePath);
        
        % 拆盒
        fields = fieldnames(rawData);
        if length(fields) == 1 && isstruct(rawData.(fields{1}))
            rawData = rawData.(fields{1});
            fields = fieldnames(rawData);
        end
        
        % 字典匹配
        aliases = {'chanlocs', 'Channel', 'channels', 'chaninfo', ...
                   'electrodes', 'locs', 'labels', 'elec'};
        matchedField = '';
        for i = 1:length(aliases)
            if ismember(aliases{i}, fields)
                matchedField = aliases{i};
                break;
            end
        end
        
        if isempty(matchedField)
            [indx, tf] = listdlg('ListString', fields, ...
                'SelectionMode', 'single', ...
                'PromptString', '未识别到通道位置字段，请手动选择:', ...
                'Name', '字段匹配', ...
                'ListSize', [250, 150]);
            if tf
                matchedField = fields{indx};
            else
                error('用户取消了字段选择。');
            end
        end
        
        chanlocs = rawData.(matchedField);
        
        % 纯坐标矩阵 [N×3] → 结构体
        if isnumeric(chanlocs) && size(chanlocs, 2) >= 3
            coords = chanlocs;
            chanlocs = struct();
            for i = 1:size(coords, 1)
                chanlocs(i).labels = sprintf('Ch%d', i);
                chanlocs(i).X = coords(i, 1);
                chanlocs(i).Y = coords(i, 2);
                chanlocs(i).Z = coords(i, 3);
            end
        end
    end