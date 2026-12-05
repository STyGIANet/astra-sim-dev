#!/bin/bash
# Microbenchmark: recursive doubling (halvingDoubling) with Harvest, BvN and static topologies.
# Produces the data behind Figure 5(a) (static / Harvest) and Figure 5(e) (BvN / Harvest).
# Usage: ./run-microbenchmark.sh EXP N_CORES   (EXP=1 runs the simulations, as in run-fig5-optical-workloads.sh)
# Requires ./generate-optical-configs.sh to have been run. Results go to acad/microbenchmark/.

EXP=$1
N_CORES=$2
source config.sh

MICRO_DIR=${PROJECT_DIR}/acad/microbenchmark
mkdir -p $MICRO_DIR
START_TIME=$SECONDS

# Same settings as run-fig5-optical-workloads.sh, restricted to recursive doubling
NODES=(64)
MSG_NAMES=(1KB 16KB 256KB 4MB 16MB 64MB 256MB 1GB)
RECONFIG_DELAYS=(10 100 1000 10000 100000 1000000 10000000) # in ns!!
BW=800 # in Gbps
ALPHA=500 # in ns
PDELAY=500 # in ns
ALG=halvingDoubling
MYWORKLOAD=AllReduce
PORT=1
RELAXATION=0
ROUTING=OPTICAL
APP_LOADBALANCE_ALG=none

run_sim () { # $1=network config, $2=output file, $3=optical routing file, $4=workload
	cd ${PROJECT_DIR}
	if [[ $EXP == 1 ]];then
		while [[ $(( $(ps aux | grep AstraSimNetwork-optimized | wc -l) )) -gt $N_CORES ]];do
			sleep 30
			echo "running experiments..."
		done
		(time "${NS3_DIR}"/build/scratch/ns3.42-AstraSimNetwork-optimized \
			--workload-configuration=$4 \
			--system-configuration=${SYSTEM_DIR}/system-$ALG-$APP_LOADBALANCE_ALG-$ALPHA.json \
			--network-configuration=$1 \
			--remote-memory-configuration=${MEMORY_DIR}/remote_memory.json \
			--logical-topology-configuration=${LOGICAL_TOPO_DIR}/logical-topo-$NODE.json \
			--optical-routing-configuration=$3 \
			--comm-group-configuration=\"empty\" > $2 2>&1; echo $2)&
		sleep 3
	fi
}

for NODE in ${NODES[@]};do
	for MSG_NAME in ${MSG_NAMES[@]};do
		WORKLOAD=${ET_WORKLOAD_DIR}/$MYWORKLOAD-$NODE-$MSG_NAME-optical
		# Harvest
		for RECONF in ${RECONFIG_DELAYS[@]};do
			run_sim ${NETWORK_DIR}/config-optical-${NODE}-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${MSG_NAME}-${ALPHA}-${PDELAY}-${BW}-${RECONF}.txt \
				$MICRO_DIR/$MYWORKLOAD-$NODE-$MSG_NAME-harvest-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${ALPHA}-${PDELAY}-${BW}-${RECONF}.out \
				${OPTICAL_ROUTING_DIR}/harvest-$ALG-$NODE-$PORT-${MSG_NAME}-$BW-$ALPHA-$PDELAY-${RECONF}-$RELAXATION.json $WORKLOAD
		done
		# Static
		run_sim ${NETWORK_DIR}/config-static-${NODE}-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${MSG_NAME}-${ALPHA}-${PDELAY}-${BW}.txt \
			$MICRO_DIR/$MYWORKLOAD-$NODE-$MSG_NAME-static-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${ALPHA}-${PDELAY}-${BW}.out \
			${OPTICAL_ROUTING_DIR}/static-$ALG-$NODE-$PORT.json $WORKLOAD
		# BvN
		run_sim ${NETWORK_DIR}/config-bvn-${NODE}-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${MSG_NAME}-${ALPHA}-${PDELAY}-${BW}-0.txt \
			$MICRO_DIR/$MYWORKLOAD-$NODE-$MSG_NAME-bvn-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${ALPHA}-${PDELAY}-${BW}-0.out \
			${OPTICAL_ROUTING_DIR}/bvn-$ALG-$NODE-$PORT-0.json $WORKLOAD
	done
done
wait  # all simulations must finish before collecting results

########## Collect results (same logic as results-fig5.sh) ##########
for N in ${NODES[@]};do
	OUT_FILE=$MICRO_DIR/$N-$ALG-$BW-$ALPHA-$PDELAY.csv
	echo "SYSTEM,MSG_NAME,RECONFIG_DELAY,RECONFIG_COUNT,TOTAL_RECONF_COST,COMPLETION_TIME" > $OUT_FILE
	for ALPHA_R in ${RECONFIG_DELAYS[@]};do
		for MSG_NAME in ${MSG_NAMES[@]};do
			for SYSTEM_NAME in harvest bvn static;do
				if [[ $SYSTEM_NAME == harvest ]];then
					TOPO_FILE=$OPTICAL_ROUTING_DIR/harvest-$ALG-$N-$PORT-$MSG_NAME-$BW-$ALPHA-$PDELAY-$ALPHA_R-$RELAXATION.json
					FCT_FILE=${RESULTS_DIR}/fct/fct-optical-${N}-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${MSG_NAME}-${ALPHA}-${PDELAY}-${BW}-${ALPHA_R}.txt
				elif [[ $SYSTEM_NAME == bvn ]];then
					TOPO_FILE=$OPTICAL_ROUTING_DIR/bvn-$ALG-$N-$PORT-0.json
					FCT_FILE=${RESULTS_DIR}/fct/fct-bvn-${N}-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${MSG_NAME}-${ALPHA}-${PDELAY}-${BW}-0.txt
				else
					TOPO_FILE=$OPTICAL_ROUTING_DIR/static-$ALG-$N-$PORT.json
					FCT_FILE=${RESULTS_DIR}/fct/fct-static-${N}-${ROUTING}-${APP_LOADBALANCE_ALG}-${ALG}-${MSG_NAME}-${ALPHA}-${PDELAY}-${BW}.txt
				fi
				SIM_TIME=$(cat $FCT_FILE | tail -n1 | awk '{print $9}')
				RECONF_COUNT=$(grep -oP '"num_of_reconfigs"\s*:\s*\K[0-9]+' "$TOPO_FILE")
				TOTAL_RECONF_COST=$(awk "BEGIN {print $RECONF_COUNT * $ALPHA_R}")
				COMPLETION_TIME=$(awk "BEGIN {print $SIM_TIME+$TOTAL_RECONF_COST}")
				echo "$SYSTEM_NAME,${MSG_NAME},$ALPHA_R,$RECONF_COUNT,$TOTAL_RECONF_COST,$COMPLETION_TIME" >> $OUT_FILE
			done
		done
	done
	# Heatmaps (Figure 5(a) static / Harvest and Figure 5(e) BvN / Harvest)
	python ${SCRIPT_DIR}/generate-fig5-heatmap.py $OUT_FILE
done
echo "Microbenchmark results written to $MICRO_DIR"
ELAPSED=$(( SECONDS - START_TIME ))
TIMING="Time taken: ${ELAPSED}s ($(( ELAPSED / 60 ))m $(( ELAPSED % 60 ))s) with $N_CORES parallel threads"
echo "$TIMING"
echo "$TIMING" >> $MICRO_DIR/timing.txt
