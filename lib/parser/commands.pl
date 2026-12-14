
% start — ждём 0x53;
% magic — уже получили 0x53, ждём 0x54;
% length_high — ждём старший байт длины;
% length_low(HighByte) — старший сохранён, ждём младший;
% payload(...) — читаем заявленное число байтов.



parser_state(payload(Length,CurrentIdx,Acc),Byte,State1,Event):-
    Length  - 1> CurrentIdx,
(    NewAcc =[Byte | Acc],
    NewIdx is  CurrentIdx + 1,
    Event =needs_more_data,
    State1 = payload(Length,NewIdx, NewAcc));
    NewAcc =[Byte | Acc],
    State1 = (payload(Length, CurrentIdx, NewAcc)),
    Event = start.
    
parser_state(payload_length_low(High),Low, payload(Length,0,[]),needs_more_data):- Length is (High << 8) + Low.
parser_state(payload_length_high,High, payload_length_low(High), needs_more_data).
parser_state(magic, 84,payload_length_high,   needs_more_data).
parser_state(start, 83, magic, needs_more_data).


handle_create_topology(counting_edges, [], hande_state(TopologyId,0,0), TopologyId).
handle_create_topology(counting_edges, [O|[N|[A|[R|Rest]]]], hande_state(TopologyId,0, EdgeCount),TopologyId):-
    EdgeCount > 0,
    (NewEdgeCount is EdgeCount -1,
     OneNodeId is (O << 8) + N ,
     AnotherNodeId is (A << 8) + R ,
     assertz(edge(OneNodeId, AnotherNodeId,  TopologyId)),
     handle_create_topology(counting_edges, Rest, hande_state(TopologyId, 0, NewEdgeCount),TopologyId)).



handle_create_topology(edge_count, [N | [C|Rest]], hande_state(TopologyId, 0,0),TopologyId):-
    EdgeCount is (N << 8) + C ,
    handle_create_topology(counting_edges, Rest, hande_state(TopologyId,0, EdgeCount),TopologyId).
handle_create_topology(counting_nodes, [I|[D|Rest]], hande_state(TopologyId, NodeCount, 0),TopologyId):-
    NodeCount > 0,
    (NewNodeCount is NodeCount -1,
    NodeId is (I << 8) + D ,
    assertz(node(NodeId, TopologyId)),
    handle_create_topology(counting_nodes, Rest, hande_state(TopologyId, NewNodeCount, 0), TopologyId));
    NodeCount =:= 0,
    handle_create_topology(edge_count, [I|[D|Rest]], hande_state(TopologyId, 0, 0),TopologyId).
handle_create_topology(node_count, [N | [C|Rest]], hande_state(TopologyId, 0,0),TopologyId):-
    NodeCount is (N << 8) + C ,
    handle_create_topology(counting_nodes, Rest, hande_state(TopologyId,NodeCount, 0),TopologyId).
handle_create_topology(start, [I | [D| Rest]], hande_state(0, 0, 0),TopologyId ):-
  TopologyId is (I << 8) + D ,
  handle_create_topology(node_count, Rest, hande_state(TopologyId, 0, 0),TopologyId).


handle_topology_map(Body, Reponse):- 
    handle_create_topology(start, Body, hande_state(0,0,0), TopologyId),
    topology_map(TopologyId, Reponse).


read_n(N, L, P, R) :-
    length(P, N),
    append(P, R, L).

bytes2_to_int(H, L, I):- I is H*256 + L.
bytes8_to_int(H7,H6,H5,H4,H3,H2,H1,H0, I):- I is H7*256^7 + H6*256^6 + H5*256^5 + H4*256^4 +H3*256^3 +H2*256^2 +H1*256 +H0.

handle_host(Host, Hosts):-
    read_n(2,Host,[H,I],Rest1),
    read_n(2,Rest1,[C,U],Rest2),
    read_n(8,Rest2,[H7,H6,H5,H4,H3,H2,H1,H0],Rest3),
    read_n(8,Rest3,[K7,K6,K5,K4,K3,K2,K1,K0],Hosts),
    %    host_resources(HostID, CPUCount, TotalMemory, AvailableMemory).
    bytes2_to_int(H,I,H_i),
    bytes2_to_int(C,U, C_c),
    bytes8_to_int(H7,H6,H5,H4,H3,H2,H1,H0, T_m),
    bytes8_to_int(K7,K6,K5,K4,K3,K2,K1,K0, A_m),
    assertz(host_resources(hostId(H_i), cpuCount(C_c), totalMemory(T_m)
			  , availableMemory(A_m))).
    

handle_host_resources(0, []).
handle_host_resources(Count, Hosts):-
    handle_host(Hosts, Rest),
    NewCount is Count - 1,
    handle_host_resources(NewCount, Rest).
    


handle_resources([H|[C | HOSTS]], Response, Length):-
    HostsCount is (H<< 8) + C,
    Length =:= HostsCount * 20 + 3,
    retractall(host_resources(_,_,_,_)),
    handle_host_resources(HostsCount, HOSTS),
    write("Done host data"),
    Response = [1].
    

dispatch_command(payload(_Length, _Idx, [3 |Body]), Response) :- handle_topology_map(Body,Response).
dispatch_command(payload(Length, _Idx, [10 |Body]), Response) :- handle_resources(Body,Response,Length).


reverse_body(payload(Length, Idx, Acc), (payload(Length,Idx,Body))):-reverse(Acc, Body).


count_nodes(Tid, Count):-findall(E, node(E,Tid), L), length(L, Count) .
count_edges(Tid, Count):-findall(X, edge(X,_,Tid), L), length(L, Count) .


agg_payload([], []).
agg_payload([[From,To]|T], Payload):-
    agg_payload(T, P0),
    append([0,From,0,To], P0, Payload). 

pack_edges(Tid, Payload):- findall([From,To], edge(From,To,Tid),B),agg_payload(B, Payload).
 
topology_map(Tid,Map):-
    count_edges(Tid,Edges),
    EdgesBytes is 3 + Edges * 4,
    pack_edges(Tid, PackedEdges),
    append([0x53,0x54,0, EdgesBytes, 0x6, 0, Tid], PackedEdges, Map).

consume_bytes([], State, State).
consume_bytes([Byte|Bytes], State0, State) :-
    parser_state(State0, Byte, State1, Event),
    % handle_test_event(Event),
    format( ' ~s ', Event) ,
    consume_bytes(Bytes, State1, State).

process_frame(Bytes, State0, _Opcode):-
    consume_bytes(Bytes,State0,State1),
    reverse_body(State1, State2),
    dispatch_command(State2,TopologyId),
    write(TopologyId).




			       
    
